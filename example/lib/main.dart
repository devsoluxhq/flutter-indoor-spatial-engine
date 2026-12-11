import 'dart:async';

import 'package:indoor_spatial_engine/indoor_spatial_engine.dart';
import 'package:material_ui/material_ui.dart';

void main() => runApp(const ExampleApp());

class ExampleApp extends StatelessWidget {
  const ExampleApp({super.key});

  @override
  Widget build(BuildContext context) => const MaterialApp(
    title: 'Indoor Spatial Engine',
    home: DiagnosticsPage(),
  );
}

class DiagnosticsPage extends StatefulWidget {
  const DiagnosticsPage({super.key});

  @override
  State<DiagnosticsPage> createState() => _DiagnosticsPageState();
}

class _DiagnosticsPageState extends State<DiagnosticsPage> {
  IndoorSpatialEngine? _engine;
  StreamSubscription<LocalizationState>? _localizationSubscription;
  StreamSubscription<SpatialDiagnostics>? _diagnosticsSubscription;
  LocalizationState _state = const Initializing();
  SpatialDiagnostics? _diagnostics;
  Object? _error;

  // Replace all values only with an approved model release. The example does
  // not ship a model and therefore never invents a valid localization setup.
  static const _configured = false;

  Future<void> _start() async {
    if (!_configured) {
      setState(() {
        _error = StateError(
          'Add a verified .ort artifact, converter metadata, and semantic '
          'contract before enabling this example.',
        );
      });
      return;
    }

    final engine = IndoorSpatialEngine(
      config: const IndoorSpatialEngineConfig(
        model: ModelArtifactSpec(
          modelAssetPath: 'assets/model/lingbot.ort',
          converterMetadataAssetPath: 'assets/model/lingbot.ort.metadata.json',
          contractAssetPath: 'assets/model/lingbot.contract.json',
          expectedModelId: 'REPLACE',
          expectedModelVersion: 'REPLACE',
          expectedSha256: '0000000000000000000000000000000000000000000000000000000000000000',
        ),
      ),
    );
    _localizationSubscription = engine.localization.listen((state) {
      if (mounted) setState(() => _state = state);
    });
    _diagnosticsSubscription = engine.diagnostics.listen((value) {
      if (mounted) setState(() => _diagnostics = value);
    });
    setState(() {
      _engine = engine;
      _error = null;
    });

    try {
      await engine.start();
    } on Object catch (error) {
      // Release the failed engine so the user can retry with a fresh one.
      final state = engine.currentState;
      await _release();
      if (mounted) {
        setState(() {
          _state = state;
          _error = error;
        });
      }
    }
  }

  Future<void> _stop() async {
    final engine = _engine;
    if (engine == null) return;
    Object? failure;
    try {
      await engine.stop();
    } on Object catch (error) {
      failure = error;
    }
    final state = engine.currentState;
    await _release();
    if (mounted) {
      setState(() {
        _state = state;
        _error = failure;
      });
    }
  }

  Future<void> _release() async {
    final engine = _engine;
    _engine = null;
    await _localizationSubscription?.cancel();
    await _diagnosticsSubscription?.cancel();
    _localizationSubscription = null;
    _diagnosticsSubscription = null;
    await engine?.dispose();
  }

  @override
  void dispose() {
    unawaited(_release());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final diagnostics = _diagnostics;
    final running = _engine != null;
    return Scaffold(
      appBar: AppBar(title: const Text('Indoor Spatial Engine')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text('Localization: ${_describe(_state)}'),
          const SizedBox(height: 8),
          Text('Platform: ${diagnostics?.platform ?? '-'}'),
          Text('AR: ${diagnostics?.arCapability ?? '-'}'),
          Text('ORT: ${diagnostics?.onnxRuntimeVersion ?? '-'}'),
          Text('EP: ${diagnostics?.preferredExecutionProvider ?? '-'}'),
          Text(
            'Provider status: ${diagnostics?.providerInitialization ?? '-'}',
          ),
          Text('AR epoch: ${diagnostics?.arSessionEpoch ?? '-'}'),
          Text('Model epoch: ${diagnostics?.modelEpoch ?? '-'}'),
          if (_state case Tracking(:final pose)) ...[
            const SizedBox(height: 8),
            Text('Position: ${pose.positionMeters}'),
            Text('Frame: ${pose.frameId}'),
          ],
          if (_error case final error?) ...[
            const SizedBox(height: 16),
            Text('Error: $error'),
          ],
          const SizedBox(height: 16),
          FilledButton(
            onPressed: running ? null : _start,
            child: const Text('Start'),
          ),
          const SizedBox(height: 8),
          OutlinedButton(
            onPressed: running ? _stop : null,
            child: const Text('Stop'),
          ),
        ],
      ),
    );
  }
}

String _describe(LocalizationState state) => switch (state) {
  Initializing() => 'initializing',
  Tracking(:final quality) => 'tracking (${quality.name})',
  Degraded() => 'degraded',
  Lost(:final reason) => 'lost (${reason.name})',
  Unavailable(:final reason) => 'unavailable (${reason.name})',
};
