#pragma once
// What the game's client says of the classes that a server sends: their names, and for each the list of its variables with their place in the object.
// Source SDK 2013's layout for x64. Read from the public, dev and x86-64 builds of December 2026, whose client.dll is alike in all of this
// (docs/RESEARCH.md, "What the client knows of fire, smoke and explosions"). Nothing here is believed before it has been looked at: a pointer has to lead into the part
// of client.dll that such a thing lies in, and a name has to be a name.
#include <windows.h>

#include <array>
#include <cstddef>
#include <cstdint>
#include <span>
#include <string_view>
#include <vector>

namespace nl::fluid {

struct RecvTable;
struct RecvProp {
  const char* name;
  int type;  // kNumber, kFraction, kPlace, or something that is not read
  int flags;
  int string_size;
  bool inside_array;
  const void* extra;
  RecvProp* array_element;
  void* array_length;
  void* proxy;  // the function that writes what came over the network into the object
  void* table_proxy;
  RecvTable* table;
  int offset;
  int stride;
  int elements;
  const char* parent_array;
};
static_assert(sizeof(RecvProp) == 96 && offsetof(RecvProp, proxy) == 48 && offsetof(RecvProp, table) == 64 && offsetof(RecvProp, offset) == 72);
struct RecvTable {
  RecvProp* props;
  int count;
  void* decoder;
  const char* name;
  bool initialized, in_list;
};
static_assert(sizeof(RecvTable) == 40 && offsetof(RecvTable, name) == 24);
struct ClientClass {
  void* create;        // for an entity
  void* create_event;  // for a temporary entity: () -> IClientNetworkable*
  const char* name;
  RecvTable* table;
  ClientClass* next;
  int id;
};
static_assert(sizeof(ClientClass) == 48 && offsetof(ClientClass, name) == 16);

// The network's side of an entity, as the engine calls it (IClientNetworkable). An entity's own table of functions has the thirteen of them in this order.
class Networkable {
 public:
  virtual void* unknown() = 0;                       // GetIClientUnknown
  virtual void release() = 0;                        // Release
  virtual ClientClass* client_class() = 0;           // GetClientClass
  virtual void should_transmit(int state) = 0;       // NotifyShouldTransmit
  virtual void before_change(int type) = 0;          // OnPreDataChanged
  virtual void after_change(int type) = 0;           // OnDataChanged
  virtual void before_update(int type) = 0;          // PreDataUpdate
  virtual void after_update(int type) = 0;           // PostDataUpdate
  virtual bool dormant() = 0;                        // IsDormant
  virtual int index() const = 0;                     // entindex
  virtual void receive(int type, void* message) = 0; // ReceiveMessage
  virtual void* object() = 0;                        // GetDataTableBasePtr: what the variables' offsets count from
  virtual void recreated() = 0;                      // SetDestroyedOnRecreateEntities
};
constexpr std::size_t kNetworkableSlots = 13;

// The mapped image of a DLL and which of its parts are code, constants and data.
class Image {
 public:
  explicit Image(HMODULE module) noexcept;
  bool valid() const noexcept { return count_ > 0; }
  bool code(const void* p, std::size_t size = 1) const noexcept { return within(p, size, Part::Code); }
  bool constant(const void* p, std::size_t size = 1) const noexcept { return within(p, size, Part::Constant); }
  bool data(const void* p, std::size_t size = 1) const noexcept { return within(p, size, Part::Data); }
  // A name among the constants: letters, digits and _ [ ] . space, at most 95 of them. Empty when it is none.
  std::string_view name(const char* p) const noexcept;
  // The one constant with this text, and the one aligned pointer to it among the data. nullptr when there is none or more than one.
  const char* only_text(std::string_view text) const noexcept;
  void* const* only_pointer(const void* to) const noexcept;

 private:
  enum class Part { Code, Constant, Data };
  struct Section {
    Part part;
    const std::uint8_t* begin;
    std::size_t size;
  };
  bool within(const void* p, std::size_t size, Part part) const noexcept;
  std::span<const Section> parts() const noexcept { return {parts_.data(), count_}; }
  std::array<Section, 24> parts_{};
  std::size_t count_ = 0;
};

// One number or vector of an object, where it lies and how it is kept there.
struct Variable {
  enum class Kind : std::uint8_t { Float, Vector, Byte, Short, Int, Entity, Colour };
  const char* name;
  int offset;
  Kind kind;
};
// All of a class's, those of its base classes and nested tables too; its own come first. What is kept in another way (strings, lists, numbers that a function of
// the game's works on) is left out.
std::vector<Variable> variables(const Image& client, const RecvTable* table);
const Variable* find(std::span<const Variable> all, std::string_view name) noexcept;
// What stands there in an object. False when it cannot be read, is of the other sort, or is no number at all. An entity comes as its index, -1 for none.
struct Vec {
  float x = 0, y = 0, z = 0;
};
bool read(const void* object, const Variable& v, double& number) noexcept;
bool read(const void* object, const Variable& v, Vec& vector) noexcept;
// Whether an object that the client handed over has a table of functions of the client's own, with so many of them.
bool is_object(const Image& client, const void* object, std::size_t functions) noexcept;

// The class of that name, when all that hangs on it looks as it should. Otherwise nullptr, and `why`.
ClientClass* find_class(const Image& client, const char* name, const char* table, const char*& why) noexcept;
// Whether a class that somebody handed over is one: used for the classes of entities.
bool is_class(const Image& client, const ClientClass* c) noexcept;

}  // namespace nl::fluid
