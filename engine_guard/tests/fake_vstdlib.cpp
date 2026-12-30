// A stand-in vstdlib.dll: its factory answers for one console-variable interface version at a time, as the game's does
// (VEngineCvar004 on the default and dev branches' engine, VEngineCvar007 on the x86-64 branch's). The test chooses the
// version. The render recipes ask no more than that (ADR 0309); a renderer switch also finds and sets two variables, whose
// functions have other places in each version.
#include <cstddef>
#include <cstdlib>
#include <cstring>
#include <string>

namespace {
const char* g_version = "VEngineCvar007";
int g_wrong = 0;  // calls of a function that is another one in this version
bool modern() { return !std::strcmp(g_version, "VEngineCvar007"); }
}  // namespace

// The two classes have the names, the places of the fields and the order of the functions that the game's have.
class ConCommandBase {
 public:
  virtual bool IsCommand() const { return false; }
  ConCommandBase* next = nullptr;
  bool registered = true;
  const char* name = nullptr;
  const char* help = "";
  int flags = 0;
};
class IConVar {
 public:
  virtual void At0(int value) = 0;  // SetValue(int), or SetValue(Color)
  virtual void At1(int value) = 0;  // SetValue(float), or SetValue(int)
  virtual void At2(int) = 0;
  virtual const char* At3() const = 0;  // GetName(), or SetValue(const char*)
  virtual const char* At4() const = 0;  // IsFlagSet(int), or GetName()
};
class ConVar : public ConCommandBase, public IConVar {
 public:
  explicit ConVar(const char* its_name) { name = its_name; }
  void At0(int value) override { modern() ? void(++g_wrong) : parent->choose(std::to_string(value).c_str()); }
  void At1(int value) override { modern() ? parent->choose(std::to_string(value).c_str()) : void(++g_wrong); }
  void At2(int) override { ++g_wrong; }
  const char* At3() const override { return modern() ? "another function" : name; }
  const char* At4() const override { return modern() ? name : "another function"; }
  void choose(const char* value) { strcpy_s(text_, value); }

  ConVar* parent = this;
  const char* standard = "4";
  const char* text = text_;
  char text_[16] = "4";
};
static_assert(sizeof(ConCommandBase) == 0x30 && offsetof(ConVar, parent) == 0x38 && offsetof(ConVar, text) == 0x48);

namespace {
ConVar g_variables[] = {ConVar("r_radiosity"), ConVar("r_worldlights"), ConVar("another")};
ConVar g_second("r_radiosity");  // another library's, which passes everything on to the first
const char* g_missing = "";      // "*": every name finds the last one; "+": r_radiosity finds the second
ConVar* variable(const char* name) {
  if (*g_missing == '*') return &g_variables[2];
  if (*g_missing == '+' && !std::strcmp(g_second.name, name)) return g_second.parent = &g_variables[0], &g_second;
  for (auto& item : g_variables)
    if (!std::strcmp(item.name, name) && std::strcmp(g_missing, name)) return &item;
  return nullptr;
}
}  // namespace

template <int I>
struct Before : Before<I - 1> {
  virtual void* Other(char (*)[I]) { return ++g_wrong, nullptr; }
};
template <>
struct Before<0> {};
struct Between : Before<12> {
  virtual ConVar* At12(const char* name) { return modern() ? (++g_wrong, nullptr) : variable(name); }
  virtual void At13() {}
  virtual void At14() {}
  virtual void At15() {}
  virtual ConVar* At16(const char* name) { return modern() ? variable(name) : (++g_wrong, nullptr); }
};
class CCvar : public Between {};
namespace {
CCvar g_console;
}

extern "C" __declspec(dllexport) void* CreateInterface(const char* name, int* code) {
  const bool known = name && std::strcmp(name, g_version) == 0;
  if (code) *code = known ? 0 : 1;
  return known ? &g_console : nullptr;
}

// The pointer is kept: pass a string that lives as long as the test.
extern "C" __declspec(dllexport) void nl_fake_cvar_version(const char* version) { g_version = version; }
extern "C" __declspec(dllexport) int nl_fake_value(const char* name) { return std::atoi(variable(name)->text); }
extern "C" __declspec(dllexport) void nl_fake_choose(const char* name, const char* value) { variable(name)->choose(value); }
extern "C" __declspec(dllexport) void nl_fake_missing(const char* name) { g_missing = name; }
extern "C" __declspec(dllexport) int nl_fake_wrong_calls() { return g_wrong; }
