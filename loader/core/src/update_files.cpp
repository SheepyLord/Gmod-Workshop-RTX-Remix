#include "nl/update_files.h"
#include "update_json.h"
#include "nl/sha256.h"
#include <algorithm>

namespace nl::update {
using detail::require;
std::string installed(std::size_t i, bool pdb) {
  return "bin/win64/" + std::string(names.at(i)) + (pdb ? ".pdb" : ".dll");
}
std::string stage(const Consent& c) {
  require(valid_hash(c.digest), "The staging identity is invalid.");
  return std::string(base) + "stage/" + c.digest + "/";
}
std::string backup(const Journal& j) {
  require(valid_version(j.old.version), "The backup version is invalid.");
  return std::string(base) + "backup/" + j.old.version + "/";
}
Pair installed_pair(Store& s, bool pdb) {
  return {s.digest(installed(0, pdb), pdb ? symbol_cap : dll_cap),
          s.digest(installed(1, pdb), pdb ? symbol_cap : dll_cap)};
}
History load_history(Store& s) {
  const auto data = s.read(history_path, record_cap);
  if (!data && s.read(journal_path, record_cap)) throw std::runtime_error("The accepted update history is missing.");
  return data ? history(*data) : History{};
}
std::optional<Journal> load_journal(Store& s) {
  const auto data = s.read(journal_path, record_cap);
  return data ? std::optional(journal(*data)) : std::nullopt;
}
std::optional<Journal> load_retired(Store& s) {
  const auto data = s.read(retired_path, record_cap);
  return data ? std::optional(journal(*data)) : std::nullopt;
}
void save(Store& s, const Journal& j) { s.write(journal_path, encode(j)); }
void save(Store& s, const History& h) {
  const auto data = encode(h);
  (void)history(data);  // never write history beyond the limits of the next reader
  s.write(history_path, data);
}
void remove_checked(Store& s, std::string_view path, std::size_t cap) {
  const auto digest = s.digest(path, cap);
  if (!digest.empty()) s.place("", path, digest, "", cap);
}
void retire(Store& s, const Journal& j) {
  // Written first: an interruption leaves both files, and the next start retires the live one again.
  s.write(retired_path, encode(j));
  remove_checked(s, journal_path, record_cap);
}
void stage_file(Store& s, const Record& r, std::size_t i, std::string_view bytes) {
  const auto& a = r.files.at(i);
  check_bytes(a, bytes);
  s.write(std::string(base) + "stage/" + r.digest + "/" + std::string(names.at(i)) + ".dll", bytes);
}
Journal prepare_consent(Store& s, const Record& reviewed, std::string_view raw, std::string_view signature,
                        std::string now, const std::string& running_hash, bool deliberate,
                        std::string_view source) {
  const auto r = authenticate(raw, signature);
  require(r.digest == reviewed.digest && r.hashes() == reviewed.hashes(), "The reviewed record changed.");
  if (const auto live = load_journal(s)) {
    require(live->phase == Phase::committed || live->phase == Phase::cancelled || live->phase == Phase::rolled_back,
            "A loader update is already pending.");
    retire(s, *live);
  }
  const auto prior = load_retired(s);
  const auto receipt = s.read(receipt_path, record_cap);
  const auto parsed = receipt ? std::optional(parse_receipt(*receipt)) : std::nullopt;
  Journal j;
  j.old.hashes = installed_pair(s);
  j.old.version = installed_version(j.old.hashes, parsed, r);
  // A symbols file is retired with the update only when the installer's receipt proves it is this loader's.
  const auto symbols = installed_pair(s, true);
  for (std::size_t i = 0; i < 2; ++i)
    if (parsed && !symbols[i].empty() && parsed->symbols[i] == symbols[i]) j.symbols[i] = symbols[i];
  j.helper = running_hash;
  require(source == package_source || source == github_source, "The update source is unknown.");
  j.source = std::string(source);
  require(running_hash == j.old.hashes[0] || running_hash == j.old.hashes[1],
          "The running bootstrap differs from the installed files.");
  auto history = load_history(s);
  require(history.sequence == r.sequence && history.digest == r.digest,
          "Review the current release again before installing.");
  const auto reason = offer(r, history, now, j.old.version, deliberate);
  if (!reason.empty()) throw std::runtime_error(reason);
  if (deliberate && history.failed.erase(r.version)) save(s, history);  // the player chose it again
  j.consent = {r.version, r.sequence, r.hashes(), std::move(now), r.digest};
  const auto dir = stage(j.consent);
  for (std::size_t i = 0; i < 2; ++i)
    require(s.digest(dir + std::string(names[i]) + ".dll", dll_cap) == j.consent.hashes[i],
            "A staged bootstrap has changed.");
  s.write(dir + "loader-update.json", raw);
  s.write(dir + "loader-update.json.sig", signature);
  const auto next = make_receipt(j.consent, parsed ? parsed->original : "");
  s.write(dir + "bootstrap-install.json", next);
  j.old_receipt = receipt ? sha256::of(*receipt) : "";
  j.new_receipt = sha256::of(next);
  save(s, j);  // the first durable consent, after both independent DLLs and the helper are ready
  if (prior && prior->phase == Phase::committed && prior->old.version != j.old.version) {
    // The one backup kept after the previous update goes now, if unchanged. Unexpected or edited files stay.
    const auto remove_kept = [&](const std::string& name, const std::string& hash, std::size_t cap) {
      try {
        const auto path = backup(*prior) + name;
        if (!hash.empty() && s.digest(path, cap) == hash) s.place("", path, hash, "", cap);
      } catch (const std::exception&) {
      }  // retention is safe after an interruption or a sharing refusal
    };
    for (std::size_t i = 0; i < 2; ++i) {
      remove_kept(std::string(names[i]) + ".dll", prior->old.hashes[i], dll_cap);
      remove_kept(std::string(names[i]) + ".pdb", prior->symbols[i], symbol_cap);
    }
    remove_kept("bootstrap-install.json", prior->old_receipt, record_cap);
  }
  return j;
}
namespace {
struct Entry {
  std::string name, live, old_hash, new_hash;
  std::size_t cap;
};
std::vector<Entry> entries(const Journal& j) {
  std::vector<Entry> result;
  for (std::size_t i = 0; i < 2; ++i)
    result.push_back({std::string(names[i]) + ".dll", installed(i), j.old.hashes[i], j.consent.hashes[i], dll_cap});
  // Only symbols the receipt proved are ours: any other .pdb beside the DLLs is left where it is.
  for (std::size_t i = 0; i < 2; ++i)
    if (!j.symbols[i].empty())
      result.push_back({std::string(names[i]) + ".pdb", installed(i, true), j.symbols[i], "", symbol_cap});
  result.push_back({"bootstrap-install.json", std::string(receipt_path), j.old_receipt, j.new_receipt, record_cap});
  return result;
}
void change_phase(Store& s, Journal& j, Phase next) {
  auto copy = j;
  copy.phase = next;
  save(s, copy);
  j = std::move(copy);
}
}  // namespace
void back_to_pending(Store& s, Journal& j) {
  auto copy = j;
  copy.tries = std::min(j.tries + 1, max_tries);
  copy.phase = copy.tries >= max_tries ? Phase::cancelled : Phase::pending;
  save(s, copy);
  j = std::move(copy);
}
void back_up(Store& s, const Journal& j) {
  require(j.phase == Phase::pending, "This update is not awaiting installation.");
  const auto dir = backup(j);
  for (const auto& f : entries(j)) {
    require(s.digest(f.live, f.cap) == f.old_hash, "An installed file changed after consent.");
    const auto kept = s.digest(dir + f.name, f.cap);
    require(kept.empty() || kept == f.old_hash, "A backup already holds different bytes.");
    if (kept.empty() && !f.old_hash.empty()) s.place(f.live, dir + f.name, "", f.old_hash, f.cap);
  }
}
void swap(Store& s, Journal& j) {
  require(j.phase == Phase::pending, "This update is not awaiting installation.");
  const auto dir = backup(j), staged = stage(j.consent);
  const auto files = entries(j);
  for (const auto& f : files) {
    require(s.digest(f.live, f.cap) == f.old_hash, "An installed file changed after consent.");
    require(s.digest(dir + f.name, f.cap) == f.old_hash, "A backup is missing or holds different bytes.");
    if (!f.new_hash.empty()) require(s.digest(staged + f.name, f.cap) == f.new_hash, "A staged update file changed.");
  }
  change_phase(s, j, Phase::swapping);
  try {
    for (const auto& f : files) s.place(staged + f.name, f.live, f.old_hash, f.new_hash, f.cap);
  } catch (const std::exception& e) {
    // A game that started meanwhile maps a DLL, and Windows refuses to replace it. If nothing was replaced,
    // the consent stands: the journal goes back to pending for the next exit.
    bool untouched = true;
    try {
      for (const auto& f : files) untouched = untouched && s.digest(f.live, f.cap) == f.old_hash;
    } catch (const std::exception&) {
      untouched = false;
    }
    if (!untouched) throw;
    back_to_pending(s, j);
    throw Deferred(std::string("Nothing was replaced: ") + e.what());
  }
  for (const auto& f : files)
    require(s.digest(f.live, f.cap) == f.new_hash, "The published files do not form the consented update.");
  change_phase(s, j, Phase::trial);
}
void undo(Store& s, Journal& j, History& h) {
  require(j.phase == Phase::swapping || j.phase == Phase::restoring || j.phase == Phase::trial ||
              j.phase == Phase::committed,
          "There is no installed update to restore.");
  const auto files = entries(j);
  for (const auto& f : files) {
    const auto actual = s.digest(f.live, f.cap);
    require(actual == f.old_hash || actual == f.new_hash, "A file changed outside this update. Its backup was kept.");
    require(s.digest(backup(j) + f.name, f.cap) == f.old_hash, "An original backup is missing or has changed.");
  }
  // Restore winmm last. An older winmm without a journal reader can only see the complete original socket state.
  const auto restore = [&] {
    for (auto i = files.rbegin(); i != files.rend(); ++i)
      if (s.digest(i->live, i->cap) != i->old_hash)
        s.place(backup(j) + i->name, i->live, i->new_hash, i->old_hash, i->cap);
  };
  if (j.phase == Phase::swapping) {
    // An interrupted swap never ran: the consent stands and the journal waits for another exit.
    restore();
    back_to_pending(s, j);
    return;
  }
  // Not offered by itself again; the review lets the player choose it deliberately (offer's `deliberate`).
  if (j.phase == Phase::trial || j.phase == Phase::committed || j.attempts >= 2) {
    h.failed.insert(j.consent.version);
    save(s, h);
  }
  change_phase(s, j, Phase::restoring);
  restore();
  change_phase(s, j, Phase::rolled_back);
}
}  // namespace nl::update
