import 'package:web/web.dart' as web;

bool backInBrowserHistory([int steps = 1]) {
  web.window.history.go(-steps);
  return true;
}
