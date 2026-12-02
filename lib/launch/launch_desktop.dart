import 'launch_adapter.dart';

LaunchInput parseCliArgsToLaunchInput(List<String> args) {
  String? app;
  String? config;
  bool printConfig = false;

  void setApp(String val) {
    if (app != null) {
      throw FormatException("Unexpected duplicate app argument '$val'");
    }
    app = val;
  }

  void setConfig(String val) {
    if (config != null) {
      throw FormatException("Unexpected duplicate config argument '$val'");
    }
    config = val;
  }

  for (var i = 0; i < args.length; i++) {
    final arg = args[i];
    if (arg == '-h' || arg == '--help') {
      continue;
    }
    if (arg == '--print-config') {
      printConfig = true;
      continue;
    }
    if (arg == '-a' || arg == '--app') {
      if (i + 1 >= args.length) {
        throw FormatException("Missing value for '$arg'");
      }
      setApp(args[++i]);
      continue;
    }
    if (arg.startsWith('--app=')) {
      setApp(arg.substring('--app='.length));
      continue;
    }
    if (arg.startsWith('-a=')) {
      setApp(arg.substring('-a='.length));
      continue;
    }
    if (arg == '-c' || arg == '--config') {
      if (i + 1 >= args.length) {
        throw FormatException("Missing value for '$arg'");
      }
      setConfig(args[++i]);
      continue;
    }
    if (arg.startsWith('--config=')) {
      setConfig(arg.substring('--config='.length));
      continue;
    }
    if (arg.startsWith('-c=')) {
      setConfig(arg.substring('-c='.length));
      continue;
    }
    if (arg.startsWith('-')) {
      throw FormatException(
        "Unsupported flag '$arg'. Pass a single app path or JSON5 config (e.g. gingaf '{mode:\"ccwsOnly\"}').",
      );
    }

    if (isConfigTarget(arg)) {
      setConfig(arg);
    } else {
      setApp(arg);
    }
  }

  final input = LaunchInput(
    app: app,
    config: config,
    printConfig: printConfig,
  );
  input.validateSingleParam();
  return input;
}

class DesktopLaunchAdapter implements LaunchAdapter {
  final List<String> args;
  final Map<String, String> dartDefines;

  const DesktopLaunchAdapter({
    required this.args,
    required this.dartDefines,
  });

  @override
  Future<LaunchInput> readFallback() async {
    return parseDefinesInput(dartDefines);
  }

  @override
  Future<LaunchInput> readInvocation() async {
    return parseCliArgsToLaunchInput(args);
  }
}
