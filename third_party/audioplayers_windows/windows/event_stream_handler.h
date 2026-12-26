#include <flutter/encodable_value.h>
#include <flutter/event_channel.h>

#include <memory>
#include <mutex>
#include <string>

using namespace flutter;

// FYONA: the sink is shared by the channel's handler and by the player. The
// player keeps reporting from its own threads, so it must never hold a bare
// pointer to something the channel owns and may already have destroyed.
template <typename T = EncodableValue>
class EventStreamSink {
 public:
  void Success(std::unique_ptr<T> _data) {
    std::unique_lock<std::mutex> _ul(m_mtx);
    if (m_sink)
      m_sink->Success(*_data);
  }

  void Error(const std::string& error_code,
             const std::string& error_message,
             const T* error_details = nullptr) {
    std::unique_lock<std::mutex> _ul(m_mtx);
    if (m_sink) {
      if (error_details != nullptr) {
        m_sink->Error(error_code, error_message, *error_details);
      } else {
        m_sink->Error(error_code, error_message);
      }
    }
  }

  void Attach(std::unique_ptr<EventSink<T>>&& events) {
    std::unique_lock<std::mutex> _ul(m_mtx);
    if (!m_closed)
      m_sink = std::move(events);
  }

  void Detach() {
    std::unique_lock<std::mutex> _ul(m_mtx);
    m_sink.reset();
  }

  // Nothing is reported any more, whoever still holds this.
  void Close() {
    std::unique_lock<std::mutex> _ul(m_mtx);
    m_closed = true;
    m_sink.reset();
  }

 private:
  std::mutex m_mtx;
  bool m_closed = false;
  std::unique_ptr<EventSink<T>> m_sink;
};

template <typename T = EncodableValue>
class EventStreamHandler : public StreamHandler<T> {
 public:
  explicit EventStreamHandler(std::shared_ptr<EventStreamSink<T>> sink)
      : m_events(std::move(sink)) {}

  virtual ~EventStreamHandler() { m_events->Detach(); }

 protected:
  std::unique_ptr<StreamHandlerError<T>> OnListenInternal(
      const T* arguments,
      std::unique_ptr<EventSink<T>>&& events) override {
    m_events->Attach(std::move(events));
    return nullptr;
  }

  std::unique_ptr<StreamHandlerError<T>> OnCancelInternal(
      const T* arguments) override {
    m_events->Detach();
    return nullptr;
  }

 private:
  std::shared_ptr<EventStreamSink<T>> m_events;
};
