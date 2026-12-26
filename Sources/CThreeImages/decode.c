#include "CThreeImages.h"

#define STB_IMAGE_IMPLEMENTATION
#define STB_IMAGE_STATIC
#define STBI_ONLY_PNG
#define STBI_ONLY_JPEG
#define STBI_NO_STDIO
#define STBI_NO_SIMD
#define STBI_NO_THREAD_LOCALS
#define STBI_MAX_DIMENSIONS 8192
#include "stb_image.h"

unsigned char *three_decode_rgba(const unsigned char *bytes, int length, int *width, int *height) {
    int channels;
    if (!stbi_info_from_memory(bytes, length, width, height, &channels)) return NULL;
    if (*width <= 0 || *height <= 0 || *width > 16777216 / *height) return NULL;
    return stbi_load_from_memory(bytes, length, width, height, &channels, 4);
}

void three_free_rgba(unsigned char *pixels) {
    stbi_image_free(pixels);
}
