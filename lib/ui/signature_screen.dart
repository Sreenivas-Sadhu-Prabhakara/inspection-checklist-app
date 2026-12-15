import 'package:flutter/material.dart';

import '../domain/inspection.dart';
import '../domain/summary.dart';
import 'widgets.dart';

/// Captures a signature on the device, with who the signer says they are.
///
/// The screen says, on the screen, what the capture is worth: it evidences
/// that somebody drew this on this device at this time. It is not an identity
/// check and this app never calls it a verified or legally binding signature.
/// The same sentence is printed on the report and quoted in the README.
class SignatureScreen extends StatefulWidget {
  const SignatureScreen({this.existing, super.key});

  /// A signature already captured for this run, so it can be replaced.
  final CapturedSignature? existing;

  @override
  State<SignatureScreen> createState() => _SignatureScreenState();
}

class _SignatureScreenState extends State<SignatureScreen> {
  late final TextEditingController _name = TextEditingController(
    text: widget.existing?.signerName ?? '',
  );
  late final TextEditingController _role = TextEditingController(
    text: widget.existing?.signerRole ?? '',
  );
  final List<List<SignaturePoint>> _strokes = <List<SignaturePoint>>[];
  Size _padSize = const Size(600, 200);

  @override
  void initState() {
    super.initState();
    final existing = widget.existing;
    if (existing != null) {
      _strokes.addAll(existing.strokes);
      _padSize = Size(
        existing.padWidth.toDouble(),
        existing.padHeight.toDouble(),
      );
    }
  }

  @override
  void dispose() {
    _name.dispose();
    _role.dispose();
    super.dispose();
  }

  void _startStroke(Offset point) {
    setState(() => _strokes.add(<SignaturePoint>[_clamp(point)]));
  }

  void _extendStroke(Offset point) {
    if (_strokes.isEmpty) return;
    setState(() => _strokes.last.add(_clamp(point)));
  }

  SignaturePoint _clamp(Offset point) => SignaturePoint(
    point.dx.clamp(0, _padSize.width).round(),
    point.dy.clamp(0, _padSize.height).round(),
  );

  void _accept() {
    if (_name.text.trim().isEmpty) {
      showNotice(
        context,
        title: 'Who signed?',
        message:
            'Type the name and the role of whoever signed. The app does not '
            'check either of them, but a signature with nobody attached to it '
            'evidences nothing at all.',
      );
      return;
    }
    if (!_strokes.any((s) => s.isNotEmpty)) {
      showNotice(
        context,
        title: 'The pad is empty',
        message: 'Nothing has been drawn in the box yet.',
      );
      return;
    }
    Navigator.of(context).pop(
      CapturedSignature(
        signerName: _name.text.trim(),
        signerRole: _role.text.trim(),
        // The device clock, read at the moment the signature is accepted.
        signedAt: DateTime.now(),
        strokes: <List<SignaturePoint>>[
          for (final stroke in _strokes)
            if (stroke.isNotEmpty) List<SignaturePoint>.unmodifiable(stroke),
        ],
        padWidth: _padSize.width.round(),
        padHeight: _padSize.height.round(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Signature')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
          children: <Widget>[
            AlertBox(
              title: 'What this signature is, and is not',
              text: signatureCaveat,
              level: FindingLevel.warning,
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _name,
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(
                labelText: 'Name of the person signing (typed in, not checked)',
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _role,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(
                labelText: 'Their role (typed in, not checked)',
              ),
            ),
            const SizedBox(height: 16),
            Text(
              'Sign in the box',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            LayoutBuilder(
              builder: (context, constraints) {
                final size = Size(constraints.maxWidth, 200);
                // Recorded with the strokes so the report can scale them
                // without distorting the shape.
                _padSize = size;
                return GestureDetector(
                  onPanStart: (details) => _startStroke(details.localPosition),
                  onPanUpdate: (details) =>
                      _extendStroke(details.localPosition),
                  child: Container(
                    key: const ValueKey<String>('signature-pad'),
                    width: size.width,
                    height: size.height,
                    decoration: BoxDecoration(
                      color: scheme.surfaceContainerHighest,
                      border: Border.all(color: scheme.outline),
                      borderRadius: const BorderRadius.all(Radius.circular(12)),
                    ),
                    child: CustomPaint(
                      painter: _StrokePainter(_strokes, scheme.onSurface),
                      size: size,
                    ),
                  ),
                );
              },
            ),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: () => setState(_strokes.clear),
              icon: const Icon(Icons.clear),
              label: const Text('Clear the box'),
            ),
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed: _accept,
              icon: const Icon(Icons.check),
              label: const Text('Attach this signature'),
            ),
          ],
        ),
      ),
    );
  }
}

/// A captured signature, drawn as it was drawn. Used on the screen that shows
/// a filed inspection; the printed report draws the same strokes as an inline
/// SVG.
class SignatureView extends StatelessWidget {
  const SignatureView({required this.signature, super.key});

  final CapturedSignature signature;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      width: double.infinity,
      height: 140,
      padding: const EdgeInsets.all(6),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest,
        border: Border.all(color: scheme.outline),
        borderRadius: const BorderRadius.all(Radius.circular(12)),
      ),
      child: FittedBox(
        child: SizedBox(
          width: signature.padWidth.toDouble(),
          height: signature.padHeight.toDouble(),
          child: CustomPaint(
            painter: _StrokePainter(signature.strokes, scheme.onSurface),
          ),
        ),
      ),
    );
  }
}

class _StrokePainter extends CustomPainter {
  _StrokePainter(this.strokes, this.ink);

  final List<List<SignaturePoint>> strokes;
  final Color ink;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = ink
      ..strokeWidth = 2.5
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..style = PaintingStyle.stroke;
    for (final stroke in strokes) {
      if (stroke.isEmpty) continue;
      if (stroke.length == 1) {
        // A tap with no drag: a dot, not an invisible stroke.
        canvas.drawCircle(
          Offset(stroke.first.x.toDouble(), stroke.first.y.toDouble()),
          1.25,
          Paint()..color = ink,
        );
        continue;
      }
      final path = Path()
        ..moveTo(stroke.first.x.toDouble(), stroke.first.y.toDouble());
      for (final point in stroke.skip(1)) {
        path.lineTo(point.x.toDouble(), point.y.toDouble());
      }
      canvas.drawPath(path, paint);
    }
  }

  @override
  bool shouldRepaint(_StrokePainter oldDelegate) => true;
}
