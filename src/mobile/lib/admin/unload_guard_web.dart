import 'dart:js_interop';

import 'package:web/web.dart' as web;

final JSFunction _handler = ((web.Event e) {
  e.preventDefault();
  (e as web.BeforeUnloadEvent).returnValue = '';
}).toJS;

bool _enabled = false;

/// Включает/выключает браузерное предупреждение `beforeunload` (закрытие или перезагрузка вкладки).
void setUnloadGuard(bool enabled) {
  if (enabled == _enabled) return;
  _enabled = enabled;
  if (enabled) {
    web.window.addEventListener('beforeunload', _handler);
  } else {
    web.window.removeEventListener('beforeunload', _handler);
  }
}
