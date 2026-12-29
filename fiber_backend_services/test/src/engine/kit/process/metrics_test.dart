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

import 'package:fiber_backend_services/src/engine/kit.dart';
import 'package:test/test.dart';

const String renderedInDart = r'''
# HELP app_sent_total Emails \\ sent.\nSecond line "q".
# TYPE app_sent_total counter
app_sent_total{template="wel\"come",kind="a\\b\nc"} 3
app_sent_total{template="plain",kind="x"} 0.5
# HELP app_level Level.
# TYPE app_level gauge
app_level -2.5
# HELP app_seconds Seconds.
# TYPE app_seconds histogram
app_seconds_bucket{route="/a",le="0.005"} 2
app_seconds_bucket{route="/a",le="0.01"} 2
app_seconds_bucket{route="/a",le="0.025"} 2
app_seconds_bucket{route="/a",le="0.05"} 2
app_seconds_bucket{route="/a",le="0.1"} 2
app_seconds_bucket{route="/a",le="0.25"} 2
app_seconds_bucket{route="/a",le="0.5"} 4
app_seconds_bucket{route="/a",le="1"} 4
app_seconds_bucket{route="/a",le="2.5"} 4
app_seconds_bucket{route="/a",le="5"} 4
app_seconds_bucket{route="/a",le="10"} 5
app_seconds_bucket{route="/a",le="+Inf"} 6
app_seconds_sum{route="/a"} 18.606
app_seconds_count{route="/a"} 6
# HELP app_custom Custom.
# TYPE app_custom histogram
app_custom_bucket{le="1e-7"} 0
app_custom_bucket{le="0.5"} 0
app_custom_bucket{le="1000000000000000.0"} 1
app_custom_bucket{le="1e+21"} 1
app_custom_bucket{le="+Inf"} 1
app_custom_sum 3
app_custom_count 1
# HELP app_numbers Numbers.
# TYPE app_numbers gauge
app_numbers{n="third"} 0.3333333333333333
app_numbers{n="big"} 1000000000000000.0
app_numbers{n="bigger"} 1e+21
app_numbers{n="tiny"} 1e-7
app_numbers{n="small"} 0.000001
app_numbers{n="mid"} 123456.789
app_numbers{n="nan"} NaN
app_numbers{n="inf"} +Inf
app_numbers{n="ninf"} -Inf
app_numbers{n="nzero"} 0
app_numbers{n="max"} 1.7976931348623157e+308
app_numbers{n="min"} 5e-324
app_numbers{n="e20"} 150000000000000000000.0
app_numbers{n="e21"} 1.5e+21
app_numbers{n="neg"} -1e-9
app_numbers{n="whole"} 42
app_numbers{n="big_frac"} 1000000000000000.5
app_numbers{n="p17"} 0.30000000000000004
app_numbers{n="n999"} 999999999999999
app_numbers{n="e16"} 12345678901234568.0
# HELP app_empty Nothing yet.
# TYPE app_empty counter
''';

PrometheusSeries gauge({required String name, required double value}) =>
    PrometheusSeries(values: [name], numbers: [value]);

final List<PrometheusFamily> families = [
  const PrometheusFamily(
    name: 'app_sent_total',
    help: 'Emails \\ sent.\nSecond line "q".',
    kind: PrometheusKind.counter,
    bounds: [],
    labels: ['template', 'kind'],
    series: [
      PrometheusSeries(values: ['wel"come', 'a\\b\nc'], numbers: [3]),
      PrometheusSeries(values: ['plain', 'x'], numbers: [0.5]),
    ],
  ),
  const PrometheusFamily(
    name: 'app_level',
    help: 'Level.',
    kind: PrometheusKind.gauge,
    bounds: [],
    labels: [],
    series: [
      PrometheusSeries(values: [], numbers: [-2.5]),
    ],
  ),
  const PrometheusFamily(
    name: 'app_seconds',
    help: 'Seconds.',
    kind: PrometheusKind.histogram,
    bounds: [0.005, 0.01, 0.025, 0.05, 0.1, 0.25, 0.5, 1, 2.5, 5, 10],
    labels: ['route'],
    series: [
      PrometheusSeries(
        values: ['/a'],
        numbers: [
          2,
          0,
          0,
          0,
          0,
          0,
          2,
          0,
          0,
          0,
          1,
          1,
          0.001 + 0.005 + 0.3 + 7 + 11 + (0.1 + 0.2),
          6,
        ],
      ),
    ],
  ),
  const PrometheusFamily(
    name: 'app_custom',
    help: 'Custom.',
    kind: PrometheusKind.histogram,
    bounds: [1e-7, 0.5, 1e15, 1e21],
    labels: [],
    series: [
      PrometheusSeries(values: [], numbers: [0, 0, 1, 0, 0, 3, 1]),
    ],
  ),
  PrometheusFamily(
    name: 'app_numbers',
    help: 'Numbers.',
    kind: PrometheusKind.gauge,
    bounds: const [],
    labels: const ['n'],
    series: [
      gauge(name: 'third', value: 1 / 3),
      gauge(name: 'big', value: 1000000000000000),
      gauge(name: 'bigger', value: 1e21),
      gauge(name: 'tiny', value: 1e-7),
      gauge(name: 'small', value: 0.000001),
      gauge(name: 'mid', value: 123456.789),
      gauge(name: 'nan', value: double.nan),
      gauge(name: 'inf', value: double.infinity),
      gauge(name: 'ninf', value: double.negativeInfinity),
      gauge(name: 'nzero', value: -0),
      gauge(name: 'max', value: double.maxFinite),
      gauge(name: 'min', value: 5e-324),
      gauge(name: 'e20', value: 1.5e20),
      gauge(name: 'e21', value: 1.5e21),
      gauge(name: 'neg', value: -1e-9),
      gauge(name: 'whole', value: 42),
      gauge(name: 'big_frac', value: 1e15 + 0.5),
      gauge(name: 'p17', value: 0.1 + 0.2),
      gauge(name: 'n999', value: 999999999999999),
      gauge(name: 'e16', value: 12345678901234568),
    ],
  ),
  const PrometheusFamily(
    name: 'app_empty',
    help: 'Nothing yet.',
    kind: PrometheusKind.counter,
    bounds: [],
    labels: [],
    series: [],
  ),
];

PrometheusFamily counter({required List<String> values, required List<double> numbers}) => PrometheusFamily(
  name: 'app_total',
  help: 'A.',
  kind: PrometheusKind.counter,
  bounds: const [],
  labels: const ['x'],
  series: [PrometheusSeries(values: values, numbers: numbers)],
);

void main() {
  group('the metrics of the process', () {
    test('counts into a declared metric and writes it on the page', () {
      // Arrange
      final handle = declareProcessMetric(
        name: 'binding_test_total',
        help: 'A.',
        kind: PrometheusKind.counter,
        labels: ['x'],
      );

      // Act
      final added = addToProcessMetric(handle: handle, values: ['a'], amount: 2);
      final again = declareProcessMetric(
        name: 'binding_test_total',
        help: 'A.',
        kind: PrometheusKind.counter,
        labels: ['x'],
      );
      final wrong = addToProcessMetric(handle: handle, values: [], amount: 1);
      final negative = addToProcessMetric(handle: handle, values: ['a'], amount: -1);

      // Assert
      expect(added, MetricRecorded.counted);
      expect(again, handle);
      expect(wrong, MetricRecorded.wrongValues);
      expect(negative, MetricRecorded.negative);
      expect(processMetricsPage(), contains('binding_test_total{x="a"} 2\n'));
    });

    test('refuses a declaration Prometheus would not read', () {
      // Arrange
      MetricRefusal? refusal;

      // Act
      try {
        declareProcessMetric(
          name: 'binding_test_seconds',
          help: 'A.',
          kind: PrometheusKind.histogram,
          labels: ['le'],
          bounds: [1],
        );
      } on MetricRefusal catch (refused) {
        refusal = refused;
      }

      // Assert
      expect(refusal?.argument, 'labels');
      expect(refusal?.label, 'le');
      expect(refusal?.message, 'is the label of a bucket');
    });
  });

  test('renders the page scribe rendered in pure Dart', () => expect(renderPrometheus(families), renderedInDart));

  test('refuses a series without its numbers or its values', () {
    expect(
      () => renderPrometheus([
        counter(values: ['a'], numbers: []),
      ]),
      throwsArgumentError,
    );
    expect(
      () => renderPrometheus([
        counter(values: [], numbers: [1]),
      ]),
      throwsA(isA<KitFailure>()),
    );
  });
}
