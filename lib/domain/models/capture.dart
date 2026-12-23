import 'ai_provider.dart';
import 'amount.dart';
import 'gemini_outcome.dart';
import 'money.dart';
import 'receipt.dart';

/// What a voice recording or a photo turned out to be.
enum CaptureKind { voice, items, receipt }

/// How far [CaptureLine.match] can be trusted, decided by the app.
enum CaptureTrust {
  /// Sure enough to be selected by itself.
  known,

  /// A catalog product that the user has to confirm.
  question,

  /// Nothing in the catalog fits.
  unknown,
}

/// One product of a [Capture].
class CaptureLine {
  const CaptureLine({
    required this.names,
    this.printed,
    this.match,
    this.trust = CaptureTrust.unknown,
    this.amount = Amount.none,
    this.price,
    this.discount,
  });

  /// The text on the receipt or package; null for voice.
  final String? printed;

  /// One to three names. A receipt: the full name in the receipt's language, its
  /// translation, the text as printed (each only when it differs). A photo of items:
  /// the name in the language of the package and its translation, or, with no name to
  /// read, guesses in the app language, the likeliest first. Voice: one.
  final List<String> names;

  /// The catalog product this is, in the catalog's own spelling; null when [trust] is
  /// [CaptureTrust.unknown].
  final String? match;
  final CaptureTrust trust;

  /// Count and the size of one unit.
  final Amount amount;

  /// What was paid for the line, after its discount; only on a receipt.
  final Money? price;

  /// What the line saved; only on a receipt.
  final Money? discount;

  String get label => match ?? names.first;
}

/// The result of one reading.
class Capture {
  const Capture({
    required this.kind,
    required this.lines,
    this.receipt,
    this.transcript,
  });

  final CaptureKind kind;

  /// Empty only for a receipt on which no product could be named.
  final List<CaptureLine> lines;

  /// Store, total and the discount no line owns; only for [CaptureKind.receipt].
  final Receipt? receipt;

  /// What was heard; only for [CaptureKind.voice].
  final String? transcript;
}

/// What a reading ended with: a [Capture], or the reason there is none.
sealed class CaptureResult {
  const CaptureResult();
}

final class CaptureRead extends CaptureResult {
  const CaptureRead(this.capture);
  final Capture capture;
}

sealed class CaptureProblem extends CaptureResult {
  const CaptureProblem({this.transcript});

  /// Set when the recording was already turned into text: a retry passes it back, so
  /// that the audio is not sent again.
  final String? transcript;
}

/// Silence, speech without products, or a photo without any.
final class CaptureNothing extends CaptureProblem {
  const CaptureNothing();
}

final class CaptureOffline extends CaptureProblem {
  const CaptureOffline({super.transcript});
}

final class CaptureLimited extends CaptureProblem {
  const CaptureLimited(
    this.provider,
    this.scope,
    this.retryIn, {
    super.transcript,
  });
  final AiProvider provider;
  final LimitScope scope;

  /// How long to wait; null when unknown.
  final Duration? retryIn;
}

/// The chosen provider has no key (or, for Cloudflare, no account id).
final class CaptureNoKey extends CaptureProblem {
  const CaptureNoKey(this.provider, {super.transcript});
  final AiProvider provider;
}

final class CaptureBadKey extends CaptureProblem {
  const CaptureBadKey(this.provider, {super.transcript});
  final AiProvider provider;
}

final class CaptureFailed extends CaptureProblem {
  const CaptureFailed({super.transcript});
}
