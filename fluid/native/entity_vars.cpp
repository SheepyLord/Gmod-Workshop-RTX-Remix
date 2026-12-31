// The variables that a server sends for an entity. See entity_vars.h.
#include "entity_vars.h"

#include <optional>
#include <unordered_map>

namespace nl::fluid::entity_vars {
namespace {

// Of the client's list of entities (IClientEntityList) only the first function is called; of the engine's lists of names (INetworkStringTableContainer,
// INetworkStringTable) one and two. The numbers and the order are Source SDK 2013's and those of the public, dev and x86-64 builds.
class EntityList {
 public:
  virtual Networkable* networkable(int index) = 0;
};
constexpr std::size_t kEntityListSlots = 9;
class NameTable {
 public:
  virtual void deleting() = 0;
  virtual const char* title() const = 0;
  virtual int id() const = 0;
  virtual int count() const = 0;
  virtual int most() const = 0;
  virtual int bits() const = 0;
  virtual void set_tick(int tick) = 0;
  virtual bool changed_since(int tick) const = 0;
  virtual int add(bool server, const char* value, int length, const void* data) = 0;
  virtual const char* text(int index) = 0;
};
constexpr std::size_t kNameTableSlots = 16;
class NameTables {
 public:
  virtual void deleting() = 0;
  virtual void* create(const char* name, int most, int size, int bits) = 0;
  virtual void remove_all() = 0;
  virtual NameTable* find(const char* name) const = 0;
};
constexpr std::size_t kNameTablesSlots = 8;

using Factory = void* (*)(const char* name, int* code);

std::optional<Image> client, engine;
EntityList* entities = nullptr;
NameTables* names = nullptr;
// One list of variables for each table; there are some 250 classes in all.
std::unordered_map<const RecvTable*, std::vector<Variable>> known;

template <class T>
T* interface_of(HMODULE module, const Image& image, const char* name, std::size_t functions) noexcept {
  const auto factory = module ? reinterpret_cast<Factory>(reinterpret_cast<void*>(GetProcAddress(module, "CreateInterface"))) : nullptr;
  auto* const object = factory ? factory(name, nullptr) : nullptr;
  return is_object(image, object, functions) ? static_cast<T*>(object) : nullptr;
}
const char* table_name(const char* name, int index) noexcept {
  if (!names || !engine || index < 0) return nullptr;
  auto* const table = names->find(name);
  if (!table || !is_object(*engine, table, kNameTableSlots) || index >= table->count()) return nullptr;
  return table->text(index);
}

}  // namespace

bool open(HMODULE client_dll, HMODULE engine_dll, const char*& why) noexcept {
  if (entities) return true;
  client.emplace(client_dll);
  engine.emplace(engine_dll);
  if (!client->valid()) return why = "the game's client is not there", false;
  entities = interface_of<EntityList>(client_dll, *client, "VClientEntityList003", kEntityListSlots);
  if (!entities) return why = "the game's list of entities looks different", false;
  names = engine->valid() ? interface_of<NameTables>(engine_dll, *engine, "VEngineClientStringTable001", kNameTablesSlots) : nullptr;
  return true;
}
void close() noexcept {
  entities = nullptr;
  names = nullptr;
  known.clear();
}
bool is_open() noexcept { return entities != nullptr; }

int blood_decal(int index) noexcept {
  const char* const raw = index < 512 ? table_name("decalprecache", index) : nullptr;
  if (!raw) return 0;
  std::string_view text(raw);
  const bool alien = text.starts_with("decals/yblood");
  if (!alien && !text.starts_with("decals/blood")) return 0;
  text.remove_prefix(alien ? 13 : 12);
  if (text.size() != 9 || text.substr(1) != "_subrect" || text.front() < '1' || text.front() > (alien ? '6' : '8')) return 0;
  return (alien ? -1 : 1) * (text.front() - '0');
}

bool look(int index, Found& out, const char*& why) noexcept {
  if (!entities) return why = "the game's list of entities is not open", false;
  if (index < 0 || index > 0x1fff) return why = "no entity has this number", false;
  auto* const entity = entities->networkable(index);
  if (!entity) return why = "there is no such entity", false;
  if (!is_object(*client, entity, kNetworkableSlots)) return why = "the entity looks different", false;
  const auto* const c = entity->client_class();
  if (!is_class(*client, c)) return why = "the entity's class looks different", false;
  try {
    auto it = known.find(c->table);
    if (it == known.end()) it = known.emplace(c->table, variables(*client, c->table)).first;
    out.variables = it->second;
  } catch (...) {
    return why = "out of memory", false;
  }
  out.class_name = client->name(c->name);
  out.object = entity->object();
  out.effect = nullptr;
  if (out.class_name == "CParticleSystem") {
    double number = -1;
    if (const auto* v = nl::fluid::find(out.variables, "m_iEffectIndex"); v && read(out.object, *v, number))
      out.effect = table_name("ParticleEffectNames", static_cast<int>(number));
  }
  return true;
}

}  // namespace nl::fluid::entity_vars
