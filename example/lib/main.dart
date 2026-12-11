import 'dart:async';

import 'package:indoor_spatial_engine/indoor_spatial_engine.dart';
import 'package:material_ui/material_ui.dart';

void main() => runApp(const ExampleApp());

class ExampleApp extends StatelessWidget {
  const ExampleApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Indoor Spatial Engine',
    theme: ThemeData(useMaterial3: true),
    home: const DiagnosticsPage(),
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
      config: IndoorSpatialEngineConfig(
        model: const ModelArtifactSpec(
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
      await engine.initialize();
      await engine.start();
    } catch (error) {
      if (mounted) setState(() => _error = error);
    }
  }

  @override
  void dispose() {
    unawaited(_localizationSubscription?.cancel());
    unawaited(_diagnosticsSubscription?.cancel());
    final engine = _engine;
    if (engine != null) unawaited(engine.dispose());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final diagnostics = _diagnostics;
    return Scaffold(
      appBar: AppBar(title: const Text('Indoor Spatial Engine')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text('Localization: ${_state.runtimeType}'),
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
          if (_state case Tracking(:final pose, :final quality)) ...[
            const SizedBox(height: 8),
            Text('Quality: ${quality.name}'),
            Text('Position: ${pose.positionMeters}'),
            Text('Frame: ${pose.frameId}'),
          ],
          if (_error != null) ...[
            const SizedBox(height: 16),
            Text('Error: $_error'),
          ],
          const SizedBox(height: 16),
          FilledButton(
            onPressed: _engine == null ? _start : null,
            child: const Text('Initialize / Start'),
          ),
        ],
      ),
    );
  }
}
