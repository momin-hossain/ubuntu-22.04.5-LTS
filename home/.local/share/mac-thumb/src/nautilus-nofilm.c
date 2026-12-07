/* Tweaks for Files (Nautilus 42), loaded only into Files via LD_PRELOAD.
 *
 * 1. No film holes on video thumbnails.
 *    Nautilus paints filmholes.png on every video preview. When that resource
 *    fails to load, nautilus_ui_frame_video() returns early, so exactly that one
 *    lookup returns NULL. Everything else passes through.
 *
 * 2. No "Recent" and "Starred" in the sidebar.
 *    Nautilus has no setting for these. Its sidebar is a GtkPlacesSidebar; we wrap
 *    that class's set_property/constructed so show-recent and
 *    show-starred-location are always FALSE. Recent files keep working in other
 *    apps (only the sidebar entry goes).
 *
 * Built without GLib headers (not installed here); the few GObject structs used
 * are declared below and are ABI-stable since GLib 2.x.
 */
#define _GNU_SOURCE
#include <dlfcn.h>
#include <stddef.h>
#include <stdlib.h>
#include <string.h>

/* ---- 1. film holes ---------------------------------------------------- */
typedef void *(*pixbuf_res_fn)(const char *, void **);

void *gdk_pixbuf_new_from_resource(const char *path, void **error)
{
    static pixbuf_res_fn real;
    if (path && strstr(path, "/org/gnome/nautilus/icons/filmholes"))
        return NULL;
    if (!real)
        real = (pixbuf_res_fn)dlsym(RTLD_NEXT, "gdk_pixbuf_new_from_resource");
    return real(path, error);
}

/* ---- 2. sidebar: no Recent / Starred ---------------------------------- */
typedef size_t GType;
typedef struct { GType g_type; union { int v_int; long v_long; void *v_ptr; double v_d; } data[2]; } GValue;
typedef struct { void *g_class; const char *name; } GParamSpec;      /* leading fields only */
typedef struct _GObject GObject;
typedef void (*set_prop_fn)(GObject *, unsigned, const GValue *, GParamSpec *);
typedef struct {
    GType g_type;                         /* GTypeClass */
    void *construct_properties;
    void *constructor;
    set_prop_fn set_property;
    void *get_property;
    void *dispose;
    void *finalize;
    void *dispatch_properties_changed;
    void *notify;
    void (*constructed)(GObject *);
} GObjectClass;                           /* leading fields only */

#define G_TYPE_BOOLEAN ((GType)(5 << 2))

static set_prop_fn orig_set_property;
static void (*orig_constructed)(GObject *);
static void (*p_g_object_set)(void *, const char *, ...);

static int hidden_prop(const GParamSpec *p)
{
    return p && p->name && (!strcmp(p->name, "show-recent") ||
                            !strcmp(p->name, "show-starred-location"));
}

static void sidebar_set_property(GObject *o, unsigned id, const GValue *v, GParamSpec *p)
{
    if (hidden_prop(p)) {
        GValue off;
        memset(&off, 0, sizeof off);
        off.g_type = G_TYPE_BOOLEAN;      /* data[0].v_int = 0 -> FALSE */
        orig_set_property(o, id, &off, p);
        return;
    }
    orig_set_property(o, id, v, p);
}

static void sidebar_constructed(GObject *o)
{
    if (orig_constructed)
        orig_constructed(o);
    /* defaults are set in _init (not via set_property): switch them off now */
    p_g_object_set(o, "show-recent", 0, "show-starred-location", 0, (void *)0);
}

static void patch_sidebar(void)
{
    GType (*get_type)(void) = (GType (*)(void))dlsym(RTLD_DEFAULT, "gtk_places_sidebar_get_type");
    void *(*class_ref)(GType) = (void *(*)(GType))dlsym(RTLD_DEFAULT, "g_type_class_ref");
    p_g_object_set = (void (*)(void *, const char *, ...))dlsym(RTLD_DEFAULT, "g_object_set");
    if (!get_type || !class_ref || !p_g_object_set)
        return;
    GObjectClass *k = class_ref(get_type());
    if (!k || k->set_property == sidebar_set_property)
        return;
    orig_set_property = k->set_property;
    orig_constructed = k->constructed;
    k->set_property = sidebar_set_property;
    k->constructed = sidebar_constructed;
}

/* Nautilus calls g_application_run once, after GTK is loaded and before any window */
typedef int (*app_run_fn)(void *, int, char **);

int g_application_run(void *app, int argc, char **argv)
{
    static app_run_fn real;
    if (!real)
        real = (app_run_fn)dlsym(RTLD_NEXT, "g_application_run");
    patch_sidebar();
    return real(app, argc, argv);
}

/* don't leak into apps launched from Files (VLC, etc.) */
__attribute__((constructor)) static void init(void) { unsetenv("LD_PRELOAD"); }
