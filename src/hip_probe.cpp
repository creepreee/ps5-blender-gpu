// hip_probe.cpp — the two gates that decide whether Cycles-on-GPU is feasible
// on this console.
//
//   gate 1: a plain kernel compiles for gfx1013, runs, and gives exact results.
//   gate 2: a hipTextureObject_t can be created and sampled (Cycles needs this
//           for every image texture).
//
// Build on the console:
//   ./scripts/build_hip_probe.sh
// or directly:
//   hipcc --offload-arch=gfx1013 -O2 hip_probe.cpp -o hip_probe
//
// WARNING: never run this with HSA_OVERRIDE_GFX_VERSION set. On this chip that
// hangs the GPU in a way that needs a power cycle to recover.

#include <hip/hip_runtime.h>

#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <vector>

#define CK(expr)                                                              \
  do {                                                                        \
    hipError_t _e = (expr);                                                   \
    if (_e != hipSuccess) {                                                   \
      std::printf("FAIL %-28s -> %s (%d)\n", #expr, hipGetErrorString(_e),    \
                  (int)_e);                                                   \
      return 1;                                                               \
    }                                                                         \
  } while (0)

static const int TEX_W = 16;
static const int TEX_H = 16;

__global__ void vadd(const float *a, const float *b, float *c, int n) {
  int i = blockIdx.x * blockDim.x + threadIdx.x;
  if (i < n) c[i] = a[i] + b[i];
}

__global__ void texSample(hipTextureObject_t tex, float *out, int n) {
  int i = blockIdx.x * blockDim.x + threadIdx.x;
  if (i >= n) return;
  float u = (float)(i % TEX_W) / (float)TEX_W;
  float v = (float)(i / TEX_W) / (float)TEX_H;
  out[i] = tex2D<float>(tex, u, v);
}

static int printDevice(void) {
  int dev = 0;
  CK(hipGetDevice(&dev));
  hipDeviceProp_t p{};
  CK(hipGetDeviceProperties(&p, dev));
  std::printf("name              : %s\n", p.name);
  std::printf("gcnArchName       : %s\n", p.gcnArchName);
  std::printf("compute capability: %d.%d\n", p.major, p.minor);
  std::printf("multiProcessorCount: %d\n", p.multiProcessorCount);
  std::printf("totalGlobalMem    : %.2f GiB\n",
              (double)p.totalGlobalMem / (1024.0 * 1024.0 * 1024.0));
  std::printf("sharedMemPerBlock : %zu bytes\n", (size_t)p.sharedMemPerBlock);
  std::printf("clockRate         : %.0f MHz\n", p.clockRate / 1000.0f);
  std::printf("warpSize          : %d\n", p.warpSize);
  std::printf("concurrentManaged : %d\n", (int)p.concurrentManagedAccess);
  std::printf("managedMemory     : %d\n", (int)p.managedMemory);
  return 0;
}

static int gate1_vectorAdd(void) {
  std::printf("\n== gate 1: vector add\n");
  const int n = 1 << 20;
  size_t bytes = (size_t)n * sizeof(float);

  std::vector<float> a(n), b(n), c(n);
  for (int i = 0; i < n; ++i) {
    a[i] = (float)i * 0.5f;
    b[i] = (float)(n - i) * 0.25f;
  }

  float *da = nullptr, *db = nullptr, *dc = nullptr;

  // Attribute a wedge to allocation vs copy: 4 KiB first, then the big one.
  {
    void *tiny = nullptr;
    std::printf("  hipMalloc(4096) ...\n");
    CK(hipMalloc(&tiny, 4096));
    CK(hipFree(tiny));
    std::printf("  tiny alloc ok\n");
  }

  std::printf("  hipMalloc(%zu) x3 ...\n", bytes);
  CK(hipMalloc(&da, bytes));
  CK(hipMalloc(&db, bytes));
  CK(hipMalloc(&dc, bytes));
  CK(hipMemcpy(da, a.data(), bytes, hipMemcpyHostToDevice));
  CK(hipMemcpy(db, b.data(), bytes, hipMemcpyHostToDevice));

  int block = 256, grid = (n + block - 1) / block;
  hipLaunchKernelGGL(vadd, dim3(grid), dim3(block), 0, 0, da, db, dc, n);
  CK(hipGetLastError());
  CK(hipDeviceSynchronize());
  CK(hipMemcpy(c.data(), dc, bytes, hipMemcpyDeviceToHost));

  int bad = 0;
  for (int i = 0; i < n; ++i) {
    float want = a[i] + b[i];
    if (c[i] != want) {
      if (bad < 5)
        std::printf("  mismatch at %d: got %f want %f\n", i, c[i], want);
      ++bad;
    }
  }
  CK(hipFree(da));
  CK(hipFree(db));
  CK(hipFree(dc));

  if (bad) {
    std::printf("gate 1 FAILED: %d/%d mismatches\n", bad, n);
    return 1;
  }
  std::printf("gate 1 PASSED: %d exact results\n", n);
  return 0;
}

static int gate2_textureObject(void) {
  std::printf("\n== gate 2: texture object\n");
  const int n = TEX_W * TEX_H;
  std::vector<float> img(n);
  for (int i = 0; i < n; ++i) img[i] = (float)i + 0.5f;

  hipChannelFormatDesc desc = hipCreateChannelDesc<float>();
  hipArray *arr = nullptr;
  hipError_t e = hipMallocArray(&arr, &desc, TEX_W, TEX_H, hipArrayDefault);
  if (e != hipSuccess) {
    std::printf("  hipMallocArray failed: %s\n", hipGetErrorString(e));
    return 1;
  }
  CK(hipMemcpy2DToArray(arr, 0, 0, img.data(), TEX_W * sizeof(float),
                        TEX_W * sizeof(float), TEX_H, hipMemcpyHostToDevice));

  hipResourceDesc res{};
  res.resType = hipResourceTypeArray;
  res.res.array.array = arr;

  hipTextureDesc tdesc{};
  tdesc.addressMode[0] = hipAddressModeClamp;
  tdesc.addressMode[1] = hipAddressModeClamp;
  tdesc.filterMode = hipFilterModePoint;
  tdesc.readMode = hipReadModeElementType;
  tdesc.normalizedCoords = 1;

  hipTextureObject_t tex = 0;
  e = hipCreateTextureObject(&tex, &res, &tdesc, nullptr);
  if (e != hipSuccess) {
    std::printf("  hipCreateTextureObject failed: %s  <-- Cycles is blocked\n",
                hipGetErrorString(e));
    return 1;
  }

  float *dout = nullptr;
  CK(hipMalloc(&dout, n * sizeof(float)));
  int block = 64, grid = (n + block - 1) / block;
  hipLaunchKernelGGL(texSample, dim3(grid), dim3(block), 0, 0, tex, dout, n);
  e = hipGetLastError();
  if (e != hipSuccess) {
    std::printf("  texture kernel launch failed: %s\n", hipGetErrorString(e));
    return 1;
  }
  CK(hipDeviceSynchronize());

  std::vector<float> out(n);
  CK(hipMemcpy(out.data(), dout, n * sizeof(float), hipMemcpyDeviceToHost));

  int bad = 0;
  for (int i = 0; i < n; ++i) {
    if (out[i] != img[i]) {
      if (bad < 5)
        std::printf("  texel %d: got %f want %f\n", i, out[i], img[i]);
      ++bad;
    }
  }
  CK(hipDestroyTextureObject(tex));
  CK(hipFreeArray(arr));
  CK(hipFree(dout));

  if (bad) {
    std::printf("gate 2 FAILED: %d/%d texels wrong\n", bad, n);
    return 1;
  }
  std::printf("gate 2 PASSED: %d texels exact\n", n);
  return 0;
}

int main(int argc, char **argv) {
  // A GPU wedge kills the process before stdio flushes; keep output unbuffered
  // so the last printed line is the last call that actually completed.
  std::setvbuf(stdout, nullptr, _IONBF, 0);

  if (const char *v = std::getenv("HSA_OVERRIDE_GFX_VERSION")) {
    std::printf("REFUSING TO RUN: HSA_OVERRIDE_GFX_VERSION=%s is set.\n", v);
    std::printf("On gfx1013 this hangs the GPU and needs a power cycle.\n");
    return 2;
  }

  int ver = 0;
  CK(hipRuntimeGetVersion(&ver));
  std::printf("HIP runtime : %d.%d.%d\n", ver / 10000000,
              (ver / 100000) % 100, (ver / 1000) % 1000);

  if (printDevice()) return 1;
  if (argc > 1 && std::strcmp(argv[1], "--device-info") == 0) return 0;
  if (argc > 1 && std::strcmp(argv[1], "--gate1-only") == 0) return gate1_vectorAdd();
  if (argc > 1 && std::strcmp(argv[1], "--gate2-only") == 0) return gate2_textureObject();

  std::printf("HSA_ENABLE_SDMA=%s\n",
              std::getenv("HSA_ENABLE_SDMA") ? std::getenv("HSA_ENABLE_SDMA") : "(unset)");

  int rc = 0;
  rc |= gate1_vectorAdd();
  rc |= gate2_textureObject();

  std::printf("\n%s\n", rc == 0 ? "ALL GATES PASSED" : "SOME GATES FAILED");
  return rc;
}
