#include "nl/signatures.h"
#include <cstdio>

int main() {
  try { nl::signatures::validate_trusted_keys(); return 0; }
  catch (const std::exception& e) { std::fprintf(stderr, "%s\n", e.what()); return 1; }
}
