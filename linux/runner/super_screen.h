#ifndef RUNNER_SUPER_SCREEN_H_
#define RUNNER_SUPER_SCREEN_H_

#include <flutter_linux/flutter_linux.h>
#include <gtk/gtk.h>

// Super lyrics on other monitors (channel `flutify/super_screen`).
//
// Each monitor the user turns on gets a full-screen window with a Flutter
// engine of its own, running the same program with an argument that makes it
// draw only the lyrics. That engine has none of the app's plugins; the
// messages from the app are passed on without looking into them.
//
// Lives as long as |main_window|.
void super_screen_attach(GtkWindow* main_window, FlView* main_view);

#endif  // RUNNER_SUPER_SCREEN_H_
