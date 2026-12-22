#include "my_application.h"

#include <flutter_linux/flutter_linux.h>
#ifdef GDK_WINDOWING_X11
#include <gdk/gdkx.h>
#endif

#include "flutter/generated_plugin_registrant.h"

struct _MyApplication {
  GtkApplication parent_instance;
  char** dart_entrypoint_arguments;
  GtkWindow* main_window;
  GSettings* gnome_interface_settings;
  FlMethodChannel* theme_channel;
  FlMethodChannel* picker_channel;
};

G_DEFINE_TYPE(MyApplication, my_application, GTK_TYPE_APPLICATION)

static gboolean is_gnome_system_dark() {
  GSettingsSchemaSource* source = g_settings_schema_source_get_default();
  if (source == nullptr) return TRUE;
  g_autoptr(GSettingsSchema) schema = g_settings_schema_source_lookup(
      source, "org.gnome.desktop.interface", TRUE);
  if (schema == nullptr ||
      !g_settings_schema_has_key(schema, "color-scheme")) {
    return TRUE;
  }
  g_autoptr(GSettings) settings = g_settings_new("org.gnome.desktop.interface");
  g_autofree gchar* scheme = g_settings_get_string(settings, "color-scheme");
  return g_strcmp0(scheme, "prefer-dark") == 0;
}

static void set_gtk_dark_theme(gboolean prefer_dark) {
  GtkSettings* settings = gtk_settings_get_default();
  if (settings != nullptr) {
    g_object_set(settings, "gtk-application-prefer-dark-theme", prefer_dark,
                 nullptr);
  }
}

static void system_theme_changed_cb(GSettings* settings,
                                    const gchar* key,
                                    gpointer user_data) {
  MyApplication* self = MY_APPLICATION(user_data);
  if (self->theme_channel == nullptr) return;
  gboolean is_dark = is_gnome_system_dark();
  g_autoptr(FlValue) arg = fl_value_new_bool(is_dark);
  fl_method_channel_invoke_method(self->theme_channel, "onSystemThemeChanged",
                                  arg, nullptr, nullptr, nullptr);
}

static void theme_method_call_cb(FlMethodChannel* channel,
                                 FlMethodCall* method_call,
                                 gpointer user_data) {
  const gchar* method = fl_method_call_get_name(method_call);
  if (g_strcmp0(method, "setDarkTheme") == 0) {
    FlValue* args = fl_method_call_get_args(method_call);
    if (args != nullptr && fl_value_get_type(args) == FL_VALUE_TYPE_BOOL) {
      set_gtk_dark_theme(fl_value_get_bool(args));
    }
    g_autoptr(FlMethodResponse) response =
        FL_METHOD_RESPONSE(fl_method_success_response_new(nullptr));
    fl_method_call_respond(method_call, response, nullptr);
  } else if (g_strcmp0(method, "getSystemDarkMode") == 0) {
    g_autoptr(FlValue) result = fl_value_new_bool(is_gnome_system_dark());
    g_autoptr(FlMethodResponse) response =
        FL_METHOD_RESPONSE(fl_method_success_response_new(result));
    fl_method_call_respond(method_call, response, nullptr);
  } else {
    g_autoptr(FlMethodResponse) response =
        FL_METHOD_RESPONSE(fl_method_not_implemented_response_new());
    fl_method_call_respond(method_call, response, nullptr);
  }
}

static void picker_method_call_cb(FlMethodChannel* channel,
                                  FlMethodCall* method_call,
                                  gpointer user_data) {
  MyApplication* self = MY_APPLICATION(user_data);
  const gchar* method = fl_method_call_get_name(method_call);
  FlValue* args = fl_method_call_get_args(method_call);

  if (g_strcmp0(method, "pickFiles") == 0) {
    gboolean multiple = TRUE;
    const gchar* title = "Select Video Recordings";
    if (args != nullptr && fl_value_get_type(args) == FL_VALUE_TYPE_MAP) {
      FlValue* mult_val = fl_value_lookup_string(args, "multiple");
      if (mult_val != nullptr &&
          fl_value_get_type(mult_val) == FL_VALUE_TYPE_BOOL) {
        multiple = fl_value_get_bool(mult_val);
      }
      FlValue* title_val = fl_value_lookup_string(args, "title");
      if (title_val != nullptr &&
          fl_value_get_type(title_val) == FL_VALUE_TYPE_STRING) {
        title = fl_value_get_string(title_val);
      }
    }

    GtkFileChooserNative* native = gtk_file_chooser_native_new(
        title, self->main_window, GTK_FILE_CHOOSER_ACTION_OPEN, "Open",
        "Cancel");
    gtk_file_chooser_set_select_multiple(GTK_FILE_CHOOSER(native), multiple);

    GtkFileFilter* filter = gtk_file_filter_new();
    gtk_file_filter_set_name(filter, "Video Files (MP4, MKV, MOV, M4V)");
    gtk_file_filter_add_pattern(filter, "*.mp4");
    gtk_file_filter_add_pattern(filter, "*.MP4");
    gtk_file_filter_add_pattern(filter, "*.mkv");
    gtk_file_filter_add_pattern(filter, "*.mov");
    gtk_file_filter_add_pattern(filter, "*.m4v");
    gtk_file_chooser_add_filter(GTK_FILE_CHOOSER(native), filter);

    GtkFileFilter* all_filter = gtk_file_filter_new();
    gtk_file_filter_set_name(all_filter, "All Files");
    gtk_file_filter_add_pattern(all_filter, "*");
    gtk_file_chooser_add_filter(GTK_FILE_CHOOSER(native), all_filter);

    g_autoptr(FlValue) list = fl_value_new_list();
    if (gtk_native_dialog_run(GTK_NATIVE_DIALOG(native)) ==
        GTK_RESPONSE_ACCEPT) {
      GSList* filenames =
          gtk_file_chooser_get_filenames(GTK_FILE_CHOOSER(native));
      for (GSList* iter = filenames; iter != nullptr; iter = iter->next) {
        gchar* path = static_cast<gchar*>(iter->data);
        fl_value_append_take(list, fl_value_new_string(path));
        g_free(path);
      }
      g_slist_free(filenames);
    }
    g_object_unref(native);

    g_autoptr(FlMethodResponse) response =
        FL_METHOD_RESPONSE(fl_method_success_response_new(list));
    fl_method_call_respond(method_call, response, nullptr);
  } else if (g_strcmp0(method, "pickDirectory") == 0) {
    const gchar* title = "Select Output Folder";
    const gchar* initial_dir = nullptr;
    if (args != nullptr && fl_value_get_type(args) == FL_VALUE_TYPE_MAP) {
      FlValue* title_val = fl_value_lookup_string(args, "title");
      if (title_val != nullptr &&
          fl_value_get_type(title_val) == FL_VALUE_TYPE_STRING) {
        title = fl_value_get_string(title_val);
      }
      FlValue* dir_val = fl_value_lookup_string(args, "initialDirectory");
      if (dir_val != nullptr &&
          fl_value_get_type(dir_val) == FL_VALUE_TYPE_STRING) {
        initial_dir = fl_value_get_string(dir_val);
      }
    }

    GtkFileChooserNative* native = gtk_file_chooser_native_new(
        title, self->main_window, GTK_FILE_CHOOSER_ACTION_SELECT_FOLDER,
        "Select", "Cancel");
    if (initial_dir != nullptr && initial_dir[0] != '\0') {
      gtk_file_chooser_set_current_folder(GTK_FILE_CHOOSER(native),
                                          initial_dir);
    }

    g_autoptr(FlValue) result = nullptr;
    if (gtk_native_dialog_run(GTK_NATIVE_DIALOG(native)) ==
        GTK_RESPONSE_ACCEPT) {
      g_autofree gchar* folder =
          gtk_file_chooser_get_filename(GTK_FILE_CHOOSER(native));
      if (folder != nullptr) {
        result = fl_value_new_string(folder);
      }
    }
    g_object_unref(native);

    g_autoptr(FlMethodResponse) response =
        FL_METHOD_RESPONSE(fl_method_success_response_new(result));
    fl_method_call_respond(method_call, response, nullptr);
  } else {
    g_autoptr(FlMethodResponse) response =
        FL_METHOD_RESPONSE(fl_method_not_implemented_response_new());
    fl_method_call_respond(method_call, response, nullptr);
  }
}

// Called when first Flutter frame received.
static void first_frame_cb(MyApplication* self, FlView* view) {
  gtk_widget_show(gtk_widget_get_toplevel(GTK_WIDGET(view)));
}

// Implements GApplication::activate.
static void my_application_activate(GApplication* application) {
  MyApplication* self = MY_APPLICATION(application);
  set_gtk_dark_theme(is_gnome_system_dark());
  GtkWindow* window =
      GTK_WINDOW(gtk_application_window_new(GTK_APPLICATION(application)));
  self->main_window = window;

  gboolean use_header_bar = TRUE;
#ifdef GDK_WINDOWING_X11
  GdkScreen* screen = gtk_window_get_screen(window);
  if (GDK_IS_X11_SCREEN(screen)) {
    const gchar* wm_name = gdk_x11_screen_get_window_manager_name(screen);
    if (g_strcmp0(wm_name, "GNOME Shell") != 0) {
      use_header_bar = FALSE;
    }
  }
#endif
  if (use_header_bar) {
    GtkHeaderBar* header_bar = GTK_HEADER_BAR(gtk_header_bar_new());
    gtk_widget_show(GTK_WIDGET(header_bar));
    gtk_header_bar_set_title(header_bar, "Hettat");
    gtk_header_bar_set_show_close_button(header_bar, TRUE);
    gtk_window_set_titlebar(window, GTK_WIDGET(header_bar));
  } else {
    gtk_window_set_title(window, "Hettat");
  }

  gtk_window_set_default_size(window, 1280, 720);

  g_autoptr(FlDartProject) project = fl_dart_project_new();
  fl_dart_project_set_dart_entrypoint_arguments(
      project, self->dart_entrypoint_arguments);

  FlView* view = fl_view_new(project);
  GdkRGBA background_color;
  gdk_rgba_parse(&background_color, "#000000");
  fl_view_set_background_color(view, &background_color);
  gtk_widget_show(GTK_WIDGET(view));
  gtk_container_add(GTK_CONTAINER(window), GTK_WIDGET(view));

  g_signal_connect_swapped(view, "first-frame", G_CALLBACK(first_frame_cb),
                           self);
  gtk_widget_realize(GTK_WIDGET(view));

  fl_register_plugins(FL_PLUGIN_REGISTRY(view));

  FlBinaryMessenger* messenger =
      fl_engine_get_binary_messenger(fl_view_get_engine(view));
  g_autoptr(FlStandardMethodCodec) codec = fl_standard_method_codec_new();

  self->theme_channel = fl_method_channel_new(
      messenger, "hettat/window_theme", FL_METHOD_CODEC(codec));
  fl_method_channel_set_method_call_handler(
      self->theme_channel, theme_method_call_cb, self, nullptr);

  self->picker_channel = fl_method_channel_new(
      messenger, "hettat/file_picker", FL_METHOD_CODEC(codec));
  fl_method_channel_set_method_call_handler(
      self->picker_channel, picker_method_call_cb, self, nullptr);

  // Listen for live GNOME system theme changes (Light <-> Dark).
  GSettingsSchemaSource* source = g_settings_schema_source_get_default();
  if (source != nullptr) {
    g_autoptr(GSettingsSchema) schema = g_settings_schema_source_lookup(
        source, "org.gnome.desktop.interface", TRUE);
    if (schema != nullptr &&
        g_settings_schema_has_key(schema, "color-scheme")) {
      self->gnome_interface_settings =
          g_settings_new("org.gnome.desktop.interface");
      g_signal_connect(self->gnome_interface_settings, "changed::color-scheme",
                       G_CALLBACK(system_theme_changed_cb), self);
    }
  }

  gtk_widget_grab_focus(GTK_WIDGET(view));
}

// Implements GApplication::local_command_line.
static gboolean my_application_local_command_line(GApplication* application,
                                                  gchar*** arguments,
                                                  int* exit_status) {
  MyApplication* self = MY_APPLICATION(application);
  self->dart_entrypoint_arguments = g_strdupv(*arguments + 1);

  g_autoptr(GError) error = nullptr;
  if (!g_application_register(application, nullptr, &error)) {
    g_warning("Failed to register: %s", error->message);
    *exit_status = 1;
    return TRUE;
  }

  g_application_activate(application);
  *exit_status = 0;

  return TRUE;
}

// Implements GApplication::startup.
static void my_application_startup(GApplication* application) {
  G_APPLICATION_CLASS(my_application_parent_class)->startup(application);
}

// Implements GApplication::shutdown.
static void my_application_shutdown(GApplication* application) {
  G_APPLICATION_CLASS(my_application_parent_class)->shutdown(application);
}

// Implements GObject::dispose.
static void my_application_dispose(GObject* object) {
  MyApplication* self = MY_APPLICATION(object);
  g_clear_object(&self->gnome_interface_settings);
  g_clear_object(&self->theme_channel);
  g_clear_object(&self->picker_channel);
  g_clear_pointer(&self->dart_entrypoint_arguments, g_strfreev);
  G_OBJECT_CLASS(my_application_parent_class)->dispose(object);
}

static void my_application_class_init(MyApplicationClass* klass) {
  G_APPLICATION_CLASS(klass)->activate = my_application_activate;
  G_APPLICATION_CLASS(klass)->local_command_line =
      my_application_local_command_line;
  G_APPLICATION_CLASS(klass)->startup = my_application_startup;
  G_APPLICATION_CLASS(klass)->shutdown = my_application_shutdown;
  G_OBJECT_CLASS(klass)->dispose = my_application_dispose;
}

static void my_application_init(MyApplication* self) {}

MyApplication* my_application_new() {
  g_set_prgname(APPLICATION_ID);

  return MY_APPLICATION(g_object_new(my_application_get_type(),
                                     "application-id", APPLICATION_ID, "flags",
                                     G_APPLICATION_NON_UNIQUE, nullptr));
}
