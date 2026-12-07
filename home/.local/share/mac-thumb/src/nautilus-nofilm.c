/* Nautilus 42 draws built-in film holes (filmholes.png) on every video thumbnail.
 * When that resource fails to load, nautilus_ui_frame_video() returns early,
 * so make exactly that one lookup return NULL. Everything else passes through. */
#define _GNU_SOURCE
#include <dlfcn.h>
#include <stdlib.h>
#include <string.h>

typedef void *(*fn_t)(const char *, void **);

void *gdk_pixbuf_new_from_resource(const char *path, void **error)
{
    static fn_t real;
    if (path && strstr(path, "/org/gnome/nautilus/icons/filmholes"))
        return NULL;
    if (!real)
        real = (fn_t)dlsym(RTLD_NEXT, "gdk_pixbuf_new_from_resource");
    return real(path, error);
}

/* don't leak into apps launched from Files (VLC, etc.) */
__attribute__((constructor)) static void init(void) { unsetenv("LD_PRELOAD"); }
