#ifndef RUNNER_SYSTEM_WIDE_X11_H_
#define RUNNER_SYSTEM_WIDE_X11_H_

#include <gtk/gtk.h>

#include <cstdint>
#include <functional>
#include <memory>
#include <vector>

class SystemWideX11 {
 public:
  SystemWideX11(GdkDisplay* display, std::function<void(int64_t)> trigger);
  ~SystemWideX11();

  bool available() const;
  std::vector<int64_t> Replace(const std::vector<int64_t>& desired);

 private:
  class Registrations;
  std::unique_ptr<Registrations> registrations_;
};

#endif  // RUNNER_SYSTEM_WIDE_X11_H_
