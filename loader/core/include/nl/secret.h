#pragma once
#include <windows.h>
#include <memory>
#include <string_view>
#include <vector>

namespace nl::signatures {
// No inline storage. Every allocation is erased, including old storage on growth and exceptional exits.
template<class T, class Storage = std::allocator<T>> struct WipingAllocator {
  using value_type = T;
  template<class U> struct rebind { using other = WipingAllocator<U, typename std::allocator_traits<Storage>::template rebind_alloc<U>>; };
  using is_always_equal = std::true_type;
  WipingAllocator() noexcept = default;
  template<class U, class V> WipingAllocator(const WipingAllocator<U, V>&) noexcept {}
  T* allocate(std::size_t count) { return Storage{}.allocate(count); }
  void deallocate(T* p, std::size_t count) noexcept {
    SecureZeroMemory(p, count * sizeof(T));
    Storage{}.deallocate(p, count);
  }
  bool operator==(const WipingAllocator&) const noexcept { return true; }
};
template<class T, class Storage = std::allocator<T>> class SecretBuffer {
 public:
  explicit SecretBuffer(std::size_t count = 0) : bytes_(count) {}
  SecretBuffer(const SecretBuffer&) = delete;
  SecretBuffer& operator=(const SecretBuffer&) = delete;
  SecretBuffer(SecretBuffer&&) noexcept = default;
  SecretBuffer& operator=(SecretBuffer&&) noexcept = default;
  T* data() noexcept { return bytes_.data(); }
  const T* data() const noexcept { return bytes_.data(); }
  std::size_t size() const noexcept { return bytes_.size(); }
  void reserve(std::size_t n) { bytes_.reserve(n); }
  void push_back(T c) { bytes_.push_back(c); }
  void append(std::basic_string_view<T> v) { bytes_.insert(bytes_.end(), v.begin(), v.end()); }
  operator std::basic_string_view<T>() const noexcept { return {data(), size()}; }
 private:
  std::vector<T, WipingAllocator<T, Storage>> bytes_;
};
using Secret = SecretBuffer<char>;
Secret decode_secret(std::string_view base64);
}  // namespace nl::signatures
