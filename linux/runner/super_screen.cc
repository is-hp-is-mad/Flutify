#include "super_screen.h"

#include <cstring>
#include <map>
#include <memory>
#include <string>
#include <vector>

namespace {

constexpr char kMirrorArgument[] = "--super-screen-mirror";

struct Monitor {
  std::string id;
  std::string name;
  GdkMonitor* monitor;
  int index;
};

std::vector<Monitor> list_monitors(GdkDisplay* display) {
  std::vector<Monitor> monitors;
  std::map<std::string, int> seen;
  const int count = gdk_display_get_n_monitors(display);
  for (int i = 0; i < count; i++) {
    GdkMonitor* monitor = gdk_display_get_monitor(display, i);
    const char* maker = gdk_monitor_get_manufacturer(monitor);
    const char* model = gdk_monitor_get_model(monitor);
    std::string name = maker != nullptr ? maker : "";
    if (model != nullptr) {
      if (!name.empty()) name += ' ';
      name += model;
    }
    std::string id = name.empty() ? "monitor" : name;
    // Two monitors of the same model.
    const int same = seen[id]++;
    if (same > 0) id += "#" + std::to_string(same + 1);
    monitors.push_back({id, name, monitor, i});
  }
  return monitors;
}

FlMethodChannel* new_channel(FlView* view, const char* name) {
  g_autoptr(FlStandardMethodCodec) codec = fl_standard_method_codec_new();
  return fl_method_channel_new(
      fl_engine_get_binary_messenger(fl_view_get_engine(view)), name,
      FL_METHOD_CODEC(codec));
}

const char* string_of(FlValue* value) {
  return value != nullptr && fl_value_get_type(value) == FL_VALUE_TYPE_STRING
             ? fl_value_get_string(value)
             : "";
}

class SuperScreen {
 public:
  SuperScreen(GtkWindow* main_window, FlView* main_view)
      : main_window_(main_window),
        display_(gtk_widget_get_display(GTK_WIDGET(main_window))),
        channel_(new_channel(main_view, "flutify/super_screen")) {
    fl_method_channel_set_method_call_handler(channel_, on_call, this, nullptr);
    added_ = g_signal_connect(display_, "monitor-added",
                              G_CALLBACK(on_monitors_changed), this);
    removed_ = g_signal_connect(display_, "monitor-removed",
                                G_CALLBACK(on_monitors_changed), this);
  }

  // The main window goes away and the program ends. The object itself stays:
  // the engines behind the hidden windows still point to it.
  void shut_down() {
    if (idle_ != 0) g_source_remove(idle_);
    idle_ = 0;
    g_signal_handler_disconnect(display_, added_);
    g_signal_handler_disconnect(display_, removed_);
    for (const auto& mirror : mirrors_) hide(mirror.second.get());
    fl_method_channel_set_method_call_handler(channel_, nullptr, nullptr,
                                              nullptr);
    g_clear_object(&channel_);
  }

  SuperScreen(const SuperScreen&) = delete;
  SuperScreen& operator=(const SuperScreen&) = delete;

 private:
  // The window on one monitor. It is only hidden when it closes, and used
  // again the next time: destroying a second Flutter engine makes GDK end the
  // whole program with an X error (GLX BadAccess).
  struct Mirror {
    SuperScreen* owner;
    std::string id;
    GtkWidget* window;
    FlMethodChannel* channel;
    bool shown;
    // The Dart side listens.
    bool ready;
  };

  static void on_call(FlMethodChannel*, FlMethodCall* call, gpointer data) {
    static_cast<SuperScreen*>(data)->handle(call);
  }

  void handle(FlMethodCall* call) {
    const char* method = fl_method_call_get_name(call);
    FlValue* args = fl_method_call_get_args(call);
    g_autoptr(FlValue) result = nullptr;
    if (strcmp(method, "displays") == 0) {
      result = displays();
    } else if (strcmp(method, "open") == 0) {
      result = fl_value_new_bool(open(string_of(args)));
    } else if (strcmp(method, "close") == 0) {
      const auto mirror = mirrors_.find(string_of(args));
      if (mirror != mirrors_.end()) hide(mirror->second.get());
    } else if (strcmp(method, "send") == 0) {
      if (args != nullptr && fl_value_get_type(args) == FL_VALUE_TYPE_MAP) {
        const auto mirror =
            mirrors_.find(string_of(fl_value_lookup_string(args, "id")));
        FlValue* message = fl_value_lookup_string(args, "message");
        if (mirror != mirrors_.end() && mirror->second->shown &&
            message != nullptr) {
          fl_method_channel_invoke_method(mirror->second->channel, "message",
                                          message, nullptr, nullptr, nullptr);
        }
      }
    } else {
      fl_method_call_respond_not_implemented(call, nullptr);
      return;
    }
    fl_method_call_respond_success(call, result, nullptr);
  }

  FlValue* displays() const {
    GdkWindow* main = gtk_widget_get_window(GTK_WIDGET(main_window_));
    GdkMonitor* current =
        main != nullptr ? gdk_display_get_monitor_at_window(display_, main)
                        : nullptr;
    FlValue* list = fl_value_new_list();
    for (const Monitor& monitor : list_monitors(display_)) {
      GdkRectangle area;
      gdk_monitor_get_geometry(monitor.monitor, &area);
      const int scale = gdk_monitor_get_scale_factor(monitor.monitor);
      FlValue* item = fl_value_new_map();
      fl_value_set_string_take(item, "id",
                               fl_value_new_string(monitor.id.c_str()));
      fl_value_set_string_take(item, "name",
                               fl_value_new_string(monitor.name.c_str()));
      fl_value_set_string_take(item, "width",
                               fl_value_new_int(area.width * scale));
      fl_value_set_string_take(item, "height",
                               fl_value_new_int(area.height * scale));
      fl_value_set_string_take(item, "current",
                               fl_value_new_bool(monitor.monitor == current));
      fl_value_append_take(list, item);
    }
    return list;
  }

  bool open(const std::string& id) {
    for (const Monitor& monitor : list_monitors(display_)) {
      if (monitor.id != id) continue;
      auto& mirror = mirrors_[id];
      if (mirror == nullptr) mirror = create(id, monitor);
      if (mirror->shown) return true;
      gtk_window_fullscreen_on_monitor(GTK_WINDOW(mirror->window),
                                       gdk_display_get_default_screen(display_),
                                       monitor.index);
      gtk_widget_show(mirror->window);
      mirror->shown = true;
      // It asked for its content only once, when it was created.
      if (mirror->ready) tell("ready", id.c_str());
      return true;
    }
    return false;
  }

  static void hide(Mirror* mirror) {
    mirror->shown = false;
    gtk_widget_hide(mirror->window);
  }

  std::unique_ptr<Mirror> create(const std::string& id,
                                 const Monitor& monitor) {
    GtkWindow* window = GTK_WINDOW(gtk_window_new(GTK_WINDOW_TOPLEVEL));
    gtk_window_set_title(window, "Flutify");
    gtk_window_set_decorated(window, FALSE);
    gtk_window_set_skip_taskbar_hint(window, TRUE);
    gtk_window_set_skip_pager_hint(window, TRUE);
    gtk_window_set_keep_above(window, TRUE);
    // The main window keeps the keyboard until this one is clicked.
    gtk_window_set_focus_on_map(window, FALSE);
    GdkRectangle area;
    gdk_monitor_get_geometry(monitor.monitor, &area);
    gtk_window_set_default_size(window, area.width, area.height);

    g_autoptr(FlDartProject) project = fl_dart_project_new();
    const char* arguments[] = {kMirrorArgument, nullptr};
    fl_dart_project_set_dart_entrypoint_arguments(
        project, const_cast<char**>(arguments));
    FlView* view = fl_view_new(project);
    GdkRGBA black;
    gdk_rgba_parse(&black, "#000000");
    fl_view_set_background_color(view, &black);
    gtk_widget_show(GTK_WIDGET(view));
    gtk_container_add(GTK_CONTAINER(window), GTK_WIDGET(view));
    gtk_widget_grab_focus(GTK_WIDGET(view));

    std::unique_ptr<Mirror> mirror(new Mirror{
        this, id, GTK_WIDGET(window),
        new_channel(view, "flutify/super_screen_mirror"), false, false});
    fl_method_channel_set_method_call_handler(mirror->channel, on_mirror_call,
                                              mirror.get(), nullptr);
    g_signal_connect(window, "delete-event", G_CALLBACK(on_delete),
                     mirror.get());
    return mirror;
  }

  static void on_mirror_call(FlMethodChannel*, FlMethodCall* call,
                             gpointer data) {
    auto* mirror = static_cast<Mirror*>(data);
    const char* method = fl_method_call_get_name(call);
    const char* argument = string_of(fl_method_call_get_args(call));
    const bool command = strcmp(method, "command") == 0;
    if (!command) mirror->ready = true;
    if (mirror->shown) {
      mirror->owner->tell(method, command ? argument : mirror->id.c_str());
    }
    fl_method_call_respond_success(call, nullptr, nullptr);
  }

  // Alt+F4. The window is hidden later, outside its own signal.
  static gboolean on_delete(GtkWidget*, GdkEvent*, gpointer data) {
    auto* mirror = static_cast<Mirror*>(data);
    SuperScreen* self = mirror->owner;
    self->closing_.push_back(mirror->id);
    if (self->idle_ == 0) self->idle_ = g_idle_add(on_idle, self);
    return TRUE;
  }

  static gboolean on_idle(gpointer data) {
    auto* self = static_cast<SuperScreen*>(data);
    self->idle_ = 0;
    std::vector<std::string> closing;
    closing.swap(self->closing_);
    for (const std::string& id : closing) {
      self->lost(id);
    }
    return G_SOURCE_REMOVE;
  }

  static void on_monitors_changed(GdkDisplay*, GdkMonitor*, gpointer data) {
    auto* self = static_cast<SuperScreen*>(data);
    std::vector<std::string> gone;
    const auto monitors = list_monitors(self->display_);
    for (const auto& mirror : self->mirrors_) {
      bool present = false;
      for (const Monitor& monitor : monitors) {
        present = present || monitor.id == mirror.first;
      }
      if (!present) gone.push_back(mirror.first);
    }
    for (const std::string& id : gone) self->lost(id);
    self->tell("displaysChanged", "");
  }

  // Closed by the user, or the monitor is gone.
  void lost(const std::string& id) {
    const auto mirror = mirrors_.find(id);
    if (mirror == mirrors_.end() || !mirror->second->shown) return;
    hide(mirror->second.get());
    tell("closed", id.c_str());
  }

  void tell(const char* method, const char* argument) {
    if (channel_ == nullptr) return;
    g_autoptr(FlValue) value = fl_value_new_string(argument);
    fl_method_channel_invoke_method(channel_, method, value, nullptr, nullptr,
                                    nullptr);
  }

  GtkWindow* main_window_;
  GdkDisplay* display_;
  FlMethodChannel* channel_;
  gulong added_ = 0;
  gulong removed_ = 0;
  guint idle_ = 0;
  std::map<std::string, std::unique_ptr<Mirror>> mirrors_;
  std::vector<std::string> closing_;
};

void on_main_destroyed(GtkWidget*, gpointer data) {
  static_cast<SuperScreen*>(data)->shut_down();
}

}  // namespace

void super_screen_attach(GtkWindow* main_window, FlView* main_view) {
  auto* super_screen = new SuperScreen(main_window, main_view);
  g_signal_connect(main_window, "destroy", G_CALLBACK(on_main_destroyed),
                   super_screen);
}
