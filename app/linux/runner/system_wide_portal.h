#ifndef RUNNER_SYSTEM_WIDE_PORTAL_H_
#define RUNNER_SYSTEM_WIDE_PORTAL_H_

#include <flutter_linux/flutter_linux.h>

#include <cstdint>
#include <memory>
#include <vector>

class SystemWidePortal {
 public:
  explicit SystemWidePortal(FlMethodChannel* channel);
  ~SystemWidePortal();

  void Replace(const std::vector<int64_t>& desired, FlMethodCall* call,
               bool refresh_layout);

 private:
  class Session;
  FlMethodChannel* channel_;
  std::shared_ptr<Session> session_;
};

#endif  // RUNNER_SYSTEM_WIDE_PORTAL_H_
