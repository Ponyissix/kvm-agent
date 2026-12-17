/* The models of eye.c on the box's AI chip, through the chip maker's own library (in the system since the factory). */
#include <dlfcn.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
typedef int (*run_fn)(int, const float **, float **);
int eye_load(run_fn fn, const char *dict, int size, int nclasses);
extern int eye_raw;
static char why[256];
const char *eye_why(void) { return why; }

/* ax_engine_type.h, 32 bit */
typedef struct { uint32_t mode, reserve[8]; } npu_attr;
typedef struct { char *name; int32_t *shape; uint8_t dims; int layout, memory, type; void *extra; uint32_t size, quant; int32_t *stride; uint64_t reserved[11]; } io_meta;
typedef struct { io_meta *in; uint32_t nin; io_meta *out; uint32_t nout; uint32_t batch; int dynamic; uint64_t reserved[13]; } io_info;
typedef struct { uint64_t phys; void *virt; uint32_t size; int32_t *stride; uint8_t nstride; uint64_t reserved[13]; } io_buffer;
typedef struct { io_buffer *in; uint32_t nin; io_buffer *out; uint32_t nout; uint32_t batch; void *setting; uint64_t reserved[12]; } io_set;
typedef struct { uint32_t set; int8_t *name; uint32_t reserve[8]; } handle_extra;

static int (*sys_init)(void), (*mem)(uint64_t *, void **, uint32_t, uint32_t, const char *), (*flush)(uint64_t, void *, uint32_t), (*inval)(uint64_t, void *, uint32_t);
static int (*init)(npu_attr *), (*attr)(npu_attr *), (*create)(void **, const void *, uint32_t, handle_extra *), (*context)(void *, void **), (*info)(void *, io_info **), (*go)(void *, void *, io_set *);
static struct { void *h, *c; io_buffer in, out; io_set io; int classes; } M[2];

static char *slurp(const char *path, size_t *size)
{
	FILE *f = fopen(path, "rb"); char *p = NULL;
	if (!f) { snprintf(why, sizeof(why), "no %s", path); return NULL; }
	fseek(f, 0, SEEK_END); *size = ftell(f); rewind(f); p = malloc(*size + 1);
	if (p && fread(p, 1, *size, f) != *size) { free(p); p = NULL; }
	fclose(f); return p;
}

int eye_run(int which, const float **in, float **out)
{
	int r;
	if (!*in) { *in = M[which].in.virt; *out = M[which].out.virt; return 0; }
	flush(M[which].in.phys, M[which].in.virt, M[which].in.size);
	if ((r = go(M[which].h, M[which].c, &M[which].io))) return snprintf(why, sizeof(why), "run %d: 0x%x", which, r), -1;
	return inval(M[which].out.phys, M[which].out.virt, M[which].out.size);
}

#define GET(lib, f, n) if (!(*(void **)&f = dlsym(lib, n))) return snprintf(why, sizeof(why), "no %s", n), -1
#define DO(what, call) if ((r = (call))) return snprintf(why, sizeof(why), "%s: 0x%x", what, r), -2

int eye_start(const char *det, const char *rec, const char *dict)
{
	const char *path[2] = { det, rec }; size_t n; char *p; int r; npu_attr a = { 0 };
	void *s = dlopen("libax_sys.so", RTLD_NOW | RTLD_GLOBAL), *e = s ? dlopen("libax_engine.so", RTLD_NOW) : NULL;

	if (!e) return snprintf(why, sizeof(why), "%s", dlerror()), -1;
	GET(s, sys_init, "AX_SYS_Init"); GET(s, mem, "AX_SYS_MemAllocCached"); GET(s, flush, "AX_SYS_MflushCache"); GET(s, inval, "AX_SYS_MinvalidateCache");
	GET(e, init, "AX_ENGINE_Init"); GET(e, attr, "AX_ENGINE_GetVNPUAttr"); GET(e, create, "AX_ENGINE_CreateHandleV2"); GET(e, context, "AX_ENGINE_CreateContextV2"); GET(e, info, "AX_ENGINE_GetIOInfo"); GET(e, go, "AX_ENGINE_RunSyncV2");
	DO("AX_SYS_Init", sys_init());
	if (attr(&a)) a.mode = 0;	/* not set up by anybody yet: all of the chip for one model */
	DO("AX_ENGINE_Init", init(&a));
	for (int i = 0; i < 2; i++) {
		handle_extra x = { 0, (int8_t *)"eye", { 0 } }; io_info *q;
		if (!(p = slurp(path[i], &n))) return -3;
		r = create(&M[i].h, p, n, &x); free(p);
		DO(path[i], r); DO("context", context(M[i].h, &M[i].c)); DO("info", info(M[i].h, &q));
		if (q->nin != 1 || q->nout != 1 || q->in[0].type != 3 || q->out[0].type != 3) return snprintf(why, sizeof(why), "%s: %u in, %u out, types %d %d", path[i], q->nin, q->nout, q->in[0].type, q->out[0].type), -4;
		M[i].in.size = q->in[0].size; M[i].out.size = q->out[0].size; M[i].classes = q->out[0].shape[q->out[0].dims - 1];
		DO("memory", mem(&M[i].in.phys, &M[i].in.virt, M[i].in.size, 128, "eye")); DO("memory", mem(&M[i].out.phys, &M[i].out.virt, M[i].out.size, 128, "eye"));
		M[i].io = (io_set){ .in = &M[i].in, .nin = 1, .out = &M[i].out, .nout = 1 };
	}
	if (!(p = slurp(dict, &n))) return -5;
	eye_raw = 1;
	return eye_load(eye_run, p, n, M[1].classes);
}
