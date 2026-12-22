#include "my_application.h"

int main(int argc, char** argv) {
  // Enable XDG Desktop Portal before GTK initializes so GtkFileChooserNative
  // opens Fedora's native GNOME Files (Nautilus) picker.
  g_setenv("GTK_USE_PORTAL", "1", TRUE);
  g_autoptr(MyApplication) app = my_application_new();
  return g_application_run(G_APPLICATION(app), argc, argv);
}
