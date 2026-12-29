#include <stdio.h>
#include <string.h>
#ifdef _WIN32
#include <io.h>
#include <fcntl.h>
#endif

int frame_size(void) {
#ifdef _WIN32
  _setmode(_fileno(stdin), _O_BINARY);
  _setmode(_fileno(stdout), _O_BINARY);
#endif
  char line[256];
  unsigned int size = 0;
  while (fgets(line, sizeof line, stdin)) {
    if (!strcmp(line, "\r\n") || !strcmp(line, "\n"))
      return size <= 128 * 1024 * 1024 ? (int)size : 0;
    if (!strncmp(line, "Content-Length:", 15))
      sscanf(line + 15, "%u", &size);
  }
  return 0;
}

int read_frame(unsigned char *data, int size) {
  return fread(data, 1, size, stdin) == (size_t)size;
}

void write_frame(const unsigned char *data, int size) {
  printf("Content-Length: %d\r\n\r\n", size);
  fwrite(data, 1, size, stdout);
  fflush(stdout);
}
