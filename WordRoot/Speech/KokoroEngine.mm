#import "KokoroEngine.h"
#import <onnxruntime/onnxruntime_cxx_api.h>

// Measured on an iPhone 15 Pro Max: a third thread gains nothing.
static const int kThreads = 2;
static const int64_t kStyleSize = 256;

static NSError *EngineError(const char *reason) {
    return [NSError errorWithDomain:@"KokoroEngine" code:1 userInfo:@{NSLocalizedDescriptionKey: @(reason)}];
}

@implementation KokoroEngine {
    std::unique_ptr<Ort::Env> _environment;
    std::unique_ptr<Ort::Session> _session;
}

- (nullable instancetype)initWithModelAt:(NSString *)path error:(NSError **)error {
    if (!(self = [super init])) { return nil; }
    try {
        _environment = std::make_unique<Ort::Env>(ORT_LOGGING_LEVEL_ERROR, "WordRoot");
        Ort::SessionOptions options;
        options.SetIntraOpNumThreads(kThreads);
        options.SetInterOpNumThreads(1);
        // Otherwise a waiting thread keeps its core busy, which costs energy and is no faster here.
        options.AddConfigEntry("session.intra_op.allow_spinning", "0");
        _session = std::make_unique<Ort::Session>(*_environment, path.fileSystemRepresentation, options);
    } catch (const std::exception &problem) {
        if (error) { *error = EngineError(problem.what()); }
        return nil;
    }
    return self;
}

- (nullable NSData *)samplesForTokens:(NSData *)tokens style:(NSData *)style speed:(float)speed error:(NSError **)error {
    const int64_t count = tokens.length / sizeof(int64_t);
    if (count == 0 || style.length != kStyleSize * sizeof(float)) {
        if (error) { *error = EngineError("The text or the voice has the wrong size"); }
        return nil;
    }
    try {
        auto memory = Ort::MemoryInfo::CreateCpu(OrtArenaAllocator, OrtMemTypeDefault);
        const int64_t tokenShape[] = {1, count}, styleShape[] = {1, kStyleSize}, speedShape[] = {1};
        // The library takes its inputs as mutable pointers and only reads them.
        Ort::Value inputs[] = {
            Ort::Value::CreateTensor<int64_t>(memory, (int64_t *)tokens.bytes, count, tokenShape, 2),
            Ort::Value::CreateTensor<float>(memory, (float *)style.bytes, kStyleSize, styleShape, 2),
            Ort::Value::CreateTensor<float>(memory, &speed, 1, speedShape, 1),
        };
        const char *inputNames[] = {"tokens", "style", "speed"}, *outputNames[] = {"audio"};
        auto result = _session->Run(Ort::RunOptions{nullptr}, inputNames, inputs, 3, outputNames, 1);
        const size_t samples = result[0].GetTensorTypeAndShapeInfo().GetElementCount();
        return [NSData dataWithBytes:result[0].GetTensorData<float>() length:samples * sizeof(float)];
    } catch (const std::exception &problem) {
        if (error) { *error = EngineError(problem.what()); }
        return nil;
    }
}
@end
