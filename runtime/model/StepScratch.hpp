#pragma once
// Modified by Sparrow (https://github.com/YanTianlong-01/sparrow) for 16GB Apple Silicon optimization.

#include "metal/MetalBackend.hpp"
#include "model/WeightMemory.hpp"

#include <functional>
#include <stdexcept>
#include <utility>
#include <vector>

namespace splash::model {

// A runtime's step scratch, given back with the weights while the engine holds no request; its
// views stay valid across a release.
class StepScratch final : public WeightMemory {
public:
  // `write` writes what the buffers held at construction, and runs again after each restore.
  StepScratch(metal::MetalBackend &backend, std::vector<metal::MetalBuffer> buffers, std::function<void()> write)
      : backend_(backend), decodeBuffers_(std::move(buffers)), writeDecode_(std::move(write)) {}

  // Sparrow (Stage B3): separate decode-needed buffers and prefill-only
  // buffers so prefill scratch can be released during decode and restored
  // before the next prefill, while idle release still handles both cleanly.
  StepScratch(metal::MetalBackend &backend, std::vector<metal::MetalBuffer> decodeBuffers,
              std::vector<metal::MetalBuffer> prefillBuffers, std::function<void()> writeDecode,
              std::function<void()> writePrefill)
      : backend_(backend), decodeBuffers_(std::move(decodeBuffers)), prefillBuffers_(std::move(prefillBuffers)),
        writeDecode_(std::move(writeDecode)), writePrefill_(std::move(writePrefill)) {}

  [[nodiscard]] bool released() const noexcept override { return released_; }
  [[nodiscard]] bool prefillReleased() const noexcept { return prefillReleased_; }

  [[nodiscard]] uint64_t releasePrefill() {
    if (released_ || prefillReleased_ || prefillBuffers_.empty()) return 0;
    uint64_t bytes = 0;
    for (const metal::MetalBuffer &buffer : prefillBuffers_) {
      bytes += buffer.sizeBytes();
      backend_.releaseMemory(buffer);
    }
    prefillReleased_ = true;
    return bytes;
  }

  void restorePrefill() {
    if (released_ || !prefillReleased_) return;
    size_t restored = 0;
    try {
      for (; restored < prefillBuffers_.size(); ++restored) backend_.restoreMemory(prefillBuffers_[restored]);
    } catch (...) {
      while (restored) backend_.releaseMemory(prefillBuffers_[--restored]);
      throw;
    }
    if (writePrefill_) writePrefill_();
    prefillReleased_ = false;
  }

  void release() override {
    if (released_) return;
    for (const metal::MetalBuffer &buffer : decodeBuffers_) backend_.releaseMemory(buffer);
    if (!prefillReleased_) {
      for (const metal::MetalBuffer &buffer : prefillBuffers_) backend_.releaseMemory(buffer);
      prefillReleased_ = true;
    }
    released_ = true;
  }

  // All of it or none.
  [[nodiscard]] bool restore(const metal::AllocationAdmission &admit) override {
    if (!released_) throw std::logic_error("step scratch is not released");
    std::vector<metal::MetalBuffer> all;
    all.reserve(decodeBuffers_.size() + prefillBuffers_.size());
    all.insert(all.end(), decodeBuffers_.begin(), decodeBuffers_.end());
    all.insert(all.end(), prefillBuffers_.begin(), prefillBuffers_.end());
    backend_.restoreMemory(all, admit, "the step scratch");
    if (writeDecode_) writeDecode_();
    if (writePrefill_) writePrefill_();
    released_ = false;
    prefillReleased_ = false;
    return true;
  }

private:
  metal::MetalBackend &backend_;
  std::vector<metal::MetalBuffer> decodeBuffers_;
  std::vector<metal::MetalBuffer> prefillBuffers_;
  std::function<void()> writeDecode_;
  std::function<void()> writePrefill_;
  bool released_ = false;
  bool prefillReleased_ = false;
};

} // namespace splash::model
