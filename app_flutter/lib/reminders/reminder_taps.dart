/// A tapped reminder waits here until the vault is open and setup is done,
/// like a split link (split/split_links.dart), then goes to the payment.
library;

class ReminderTaps {
  ReminderTaps();
  static final ReminderTaps instance = ReminderTaps();

  String? _pending;
  void Function(String open)? _handler;

  /// A tap: only the last one waits.
  void add(String open) {
    final h = _handler;
    if (h != null) {
      h(open);
    } else {
      _pending = open;
    }
  }

  void attach(void Function(String open) handler) {
    _handler = handler;
    final waiting = _pending;
    _pending = null;
    if (waiting != null) handler(waiting);
  }

  void detach(void Function(String open) handler) {
    if (_handler == handler) _handler = null;
  }
}
