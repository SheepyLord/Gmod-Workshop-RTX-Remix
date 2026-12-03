#include "nl/journal.h"

namespace {

// nlctl runs one command on its main thread. Its discovery read and its read under the
// deployment lock share a parse for that command. Only the executable links this scope.
const nl::journal::KeepParsed command_journal;

}  // namespace
