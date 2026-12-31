#ifndef RUNNER_FRAME_GUARD_H_
#define RUNNER_FRAME_GUARD_H_

// Works around a crash in the Flutter 3.44 engine on X11, where every frame
// goes from the raster thread to GTK through a pixel buffer. When GTK resizes
// the window and no frame of the new size arrives within 100 ms (slow without
// a GPU), the engine uploads the old buffer as if it already had the new size
// and reads past its end.
//
// Call once on the GTK thread, before the first FlView is created. Wayland
// passes frames as shared textures and never gets here.
//
// Flutter 3.47 fixed this in fl_compositor_opengl.cc: remove this file once
// Linux builds use that version.
void frame_guard_install();

#endif  // RUNNER_FRAME_GUARD_H_
