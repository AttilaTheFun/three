#ifndef THREE_IMAGES_H
#define THREE_IMAGES_H
unsigned char *three_decode_rgba(const unsigned char *bytes, int length, int *width, int *height);
void three_free_rgba(unsigned char *pixels);
#endif
