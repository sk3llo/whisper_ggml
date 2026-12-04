#if defined(__GNUC__)
// Attributes to prevent 'unused' function from being removed and to make it visible
#define FUNCTION_ATTRIBUTE __attribute__((visibility("default"))) __attribute__((used))
#elif defined(_MSC_VER)
// Marking a function for export
#define FUNCTION_ATTRIBUTE __declspec(dllexport)
#else
#define FUNCTION_ATTRIBUTE
#endif

#ifdef __cplusplus
extern "C"
{
#endif

    FUNCTION_ATTRIBUTE
    void whisper_ggml_free_response(char *response);

    FUNCTION_ATTRIBUTE
    char *request(char *body);

#ifdef __cplusplus
}
#endif