# Runtime configuration

The converter only produces and validates the portable `.ort` artifact. Execution providers are selected by the mobile application when it creates the ONNX Runtime session.

## iOS 26+

Register the **CoreML Execution Provider** before creating the ORT session. CoreML is the only configured non-CPU execution provider; the regular ORT CPU Execution Provider remains available as fallback for unsupported operators. Treat CoreML provider availability/initialization separately from the OS version and handle failure explicitly. Do not assume that successful registration means 100% graph offload.

## Android API 27+

When `SDK_INT >= 27`, register **NNAPI** before creating the ORT session. NNAPI is the only configured non-CPU execution provider; the regular ORT CPU Execution Provider may remain available for unsupported graph nodes. If NNAPI initialization fails, emit an explicit diagnostic and follow the application's defined CPU-fallback policy. Do not silently substitute QNN, XNNPACK, a GPU provider/delegate, or another hardware accelerator.

Do not blindly enable `NNAPI_FLAG_CPU_DISABLED`; if the application later considers it, guard it by the correct Android API level and validate it with device-specific performance and correctness measurements.

## Android API 26

When `SDK_INT == 26`, **do not register or initialize NNAPI**. Create a CPU-only ORT session.

## Device validation boundary

The macOS conversion-time CPU load test proves only that the generated ORT artifact is readable by the pinned ONNX Runtime. Production validation still requires physical iOS 26+, Android API 26, and Android API 27+ devices. Measure provider initialization and graph partitioning, CPU fallback, numerical correctness, model initialization time, inference latency, memory use, and sustained inference behavior.
