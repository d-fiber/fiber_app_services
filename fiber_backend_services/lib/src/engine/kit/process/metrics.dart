// Copyright (C) 2026 Fiber
//
// All rights reserved. This script, including its code and logic, is the
// exclusive property of Fiber. Redistribution, reproduction,
// or modification of any part of this script is strictly prohibited
// without prior written permission from Fiber.
//
// Conditions of use:
// - The code may not be copied, duplicated, or used, in whole or in part,
//   for any purpose without explicit authorization.
// - Redistribution of this code, with or without modification, is not
//   permitted unless expressly agreed upon by Fiber.
// - The name "Fiber" and any associated branding, logos, or
//   trademarks may not be used to endorse or promote derived products
//   or services without prior written approval.
//
// Disclaimer:
// THIS SCRIPT AND ITS CODE ARE PROVIDED "AS IS" WITHOUT WARRANTY OF ANY KIND,
// EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO WARRANTIES OF MERCHANTABILITY,
// FITNESS FOR A PARTICULAR PURPOSE, OR NON-INFRINGEMENT. IN NO EVENT SHALL
// Fiber BE LIABLE FOR ANY DIRECT, INDIRECT, INCIDENTAL, SPECIAL,
// EXEMPLARY, OR CONSEQUENTIAL DAMAGES (INCLUDING BUT NOT LIMITED TO LOSS OF USE,
// DATA, PROFITS, OR BUSINESS INTERRUPTION) ARISING OUT OF OR RELATED TO THE USE
// OR INABILITY TO USE THIS SCRIPT, EVEN IF ADVISED OF THE POSSIBILITY OF SUCH DAMAGE.
//
// Unauthorized copying or reproduction of this script, in whole or in part,
// is a violation of applicable intellectual property laws and will result
// in legal action.

import 'package:fiber_backend_services/src/engine/kit/call/call.dart';

/// The operations of `engine_kit::op` this file calls.
abstract final class _Op {
  /// `METRICS_RENDER`.
  static const int render = 0x1101;

  /// `METRICS_DECLARE`.
  static const int declare = 0x1102;

  /// `METRICS_ADD`.
  static const int add = 0x1103;

  /// `METRICS_SET`.
  static const int set = 0x1104;

  /// `METRICS_OBSERVE`.
  static const int observe = 0x1105;

  /// `METRICS_PAGE`.
  static const int page = 0x1106;

  /// `METRICS_RESET`.
  static const int reset = 0x1107;
}

/// The kind of a metric, as the text format of Prometheus names it after
/// `# TYPE`, in the order the kit numbers them.
enum PrometheusKind {
  /// A count that only goes up.
  counter,

  /// A value that goes up and down.
  gauge,

  /// Observations counted by bucket.
  histogram,
}

/// One metric handed to [renderPrometheus]: its name, its help, its kind,
/// the bounds of its buckets, its label names and its series.
final class PrometheusFamily {
  /// The name of the metric, checked against the rule of Prometheus by the
  /// caller.
  final String name;

  /// The sentence written after `# HELP`.
  final String help;

  /// The kind of the metric.
  final PrometheusKind kind;

  /// The upper bounds of the buckets of a histogram, increasing; empty for
  /// the other kinds.
  final List<double> bounds;

  /// The names of the labels, in the order each series gives its values.
  final List<String> labels;

  /// The series, in the order they are written.
  final List<PrometheusSeries> series;

  /// The metric [name] of [kind], described by [help], with the label
  /// names [labels], the upper [bounds] of a histogram and its [series].
  const PrometheusFamily({
    required this.name,
    required this.help,
    required this.kind,
    required this.bounds,
    required this.labels,
    required this.series,
  });
}

/// One series of a [PrometheusFamily]: the values of its labels and its
/// numbers.
final class PrometheusSeries {
  /// The value of each label, one per name of its family.
  final List<String> values;

  /// For a counter or a gauge, its value; for a histogram, its count per
  /// bucket, not cumulative, then the count past the last bound, the sum
  /// and the number of its observations.
  final List<double> numbers;

  /// The series whose labels take [values] and which holds [numbers].
  const PrometheusSeries({required this.values, required this.numbers});
}

/// The page of [families] in the text format of Prometheus, version 0.0.4,
/// written by the kit.
///
/// Each family is written as its `# HELP` and `# TYPE` lines and one line
/// per series, a histogram as its cumulative buckets, its sum and its
/// count. Label values have their backslashes, double quotes and line
/// breaks escaped; a whole number below 10^15 is written without a decimal
/// point, and any other number in its shortest form.
///
/// Throws an [ArgumentError] when a series does not hold the numbers its
/// kind needs, one for a counter or a gauge and the bounds and three more
/// for a histogram, and a [KitFailure] when it does not give one value per
/// label.
///
/// ```dart
/// renderPrometheus([
///   PrometheusFamily(
///     name: 'app_sent_total',
///     help: 'Emails sent.',
///     kind: PrometheusKind.counter,
///     bounds: const [],
///     labels: const ['template'],
///     series: [PrometheusSeries(values: const ['welcome'], numbers: const [3])],
///   ),
/// ]);
/// // # HELP app_sent_total Emails sent.
/// // # TYPE app_sent_total counter
/// // app_sent_total{template="welcome"} 3
/// ```
String renderPrometheus(List<PrometheusFamily> families) => kitCall(
  op: _Op.render,
  write: (arguments) {
    arguments.u32(families.length);
    for (final family in families) {
      arguments
        ..text(family.name)
        ..text(family.help)
        ..u8(family.kind.index)
        ..u32(family.bounds.length);
      family.bounds.forEach(arguments.f64);
      arguments
        ..texts(family.labels)
        ..u32(family.series.length);
      final width = family.kind == PrometheusKind.histogram ? family.bounds.length + 3 : 1;
      for (final series in family.series) {
        if (series.numbers.length != width) {
          throw ArgumentError.value(
            series.numbers,
            'numbers',
            'a series of ${family.name} needs $width numbers',
          );
        }
        arguments.texts(series.values);
        series.numbers.forEach(arguments.f64);
      }
    }
  },
).text();

/// Why the kit refused to declare a metric of the process: the
/// [argument] at fault (`name`, `labels` or `buckets`), the [label] at
/// fault when it is one, and what it must be, as a clause such as
/// `is not a metric name`.
final class MetricRefusal implements Exception {
  /// `name`, `labels` or `buckets`.
  final String argument;

  /// The label at fault, when [argument] is `labels`.
  final String? label;

  /// What the argument must be, or why it cannot be used.
  final String message;

  /// The refusal of [argument], read from the kit.
  const MetricRefusal({
    required this.argument,
    required this.label,
    required this.message,
  });

  @override
  String toString() => 'MetricRefusal: $argument $message';
}

/// What a value counted into a metric of the process did, in the order the
/// kit numbers them.
enum MetricRecorded {
  /// The value was counted.
  counted,

  /// The value was counted under the series whose every label is `other`,
  /// the first time the metric ran out of series, so that the caller can
  /// warn once.
  overflowed,

  /// The call gave another number of label values than the metric has
  /// labels; nothing was counted.
  wrongValues,

  /// A counter was given a negative amount; nothing was counted.
  negative,

  /// The metric was forgotten by [resetProcessMetrics]; nothing was
  /// counted.
  gone,
}

/// The metrics every isolate of the process shares, kept by `engine-kit`
/// so that a scrape reads them all at once.
///
/// A metric keeps at most 1000 series; past them a value counts under
/// `other`.
///
/// ```dart
/// final sent = declareProcessMetric(
///   name: 'app_sent_total',
///   help: 'Emails sent.',
///   kind: PrometheusKind.counter,
///   labels: ['template'],
/// );
/// addToProcessMetric(handle: sent, values: ['welcome'], amount: 1);
/// processMetricsPage(); // ... app_sent_total{template="welcome"} 1
/// ```
///
/// Gives the handle of the metric, the same for a second declaration of
/// the same name and shape, and throws a [MetricRefusal] for a name, a
/// label or buckets Prometheus would not read, or for a name declared
/// with another shape.
int declareProcessMetric({
  required String name,
  required String help,
  required PrometheusKind kind,
  List<String> labels = const [],
  List<double> bounds = const [],
}) {
  final answer = kitCall(
    op: _Op.declare,
    write: (arguments) {
      arguments
        ..text(name)
        ..text(help)
        ..u8(kind.index)
        ..texts(labels)
        ..u32(bounds.length);
      for (final bound in bounds) {
        arguments.f64(bound);
      }
    },
  );
  if (answer.u8() == 0) return answer.u64();
  throw MetricRefusal(
    argument: answer.text(),
    label: answer.optionalText(),
    message: answer.text(),
  );
}

/// Adds [amount] to the series [values] of the counter or gauge [handle].
MetricRecorded addToProcessMetric({
  required int handle,
  required List<String> values,
  required double amount,
}) => _record(op: _Op.add, handle: handle, values: values, number: amount);

/// Sets the series [values] of the gauge [handle] to [value].
MetricRecorded setProcessMetric({
  required int handle,
  required List<String> values,
  required double value,
}) => _record(op: _Op.set, handle: handle, values: values, number: value);

/// Counts [value] in the series [values] of the histogram [handle].
MetricRecorded observeProcessMetric({
  required int handle,
  required List<String> values,
  required double value,
}) => _record(op: _Op.observe, handle: handle, values: values, number: value);

/// The page of the metrics of the process in the text format of
/// Prometheus, in the order declared.
String processMetricsPage() => kitCall(op: _Op.page, write: (_) {}).text();

/// Forgets every metric of the process, for tests; the handles given
/// before count nothing.
void resetProcessMetrics() => kitCall(op: _Op.reset, write: (_) {});

/// Runs the recording [op] on the series [values] of [handle].
MetricRecorded _record({
  required int op,
  required int handle,
  required List<String> values,
  required double number,
}) =>
    MetricRecorded.values[kitCall(
      op: op,
      write: (arguments) => arguments
        ..u64(handle)
        ..texts(values)
        ..f64(number),
    ).u8()];
