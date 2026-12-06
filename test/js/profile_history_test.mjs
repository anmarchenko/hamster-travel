import test from 'node:test';
import assert from 'node:assert/strict';
import { orderYearlySegments } from '../../assets/js/profile_history.js';

function visibleSegments(datasets, year) {
  return datasets.filter(dataset => dataset.data[year] !== 0);
}

test('orders each year independently when country sizes reverse, preserving tooltip identity', () => {
  const source = [
    { key: 'country:A', label: 'Country A', data: [8, 1], partial: [false, true] },
    { key: 'country:B', label: 'Country B', data: [2, 9], partial: [false, false] },
    { key: 'country:C', label: 'Country C', data: [4, 4], partial: [false, false] },
  ];
  const original = structuredClone(source);
  const datasets = orderYearlySegments(source, 2);

  assert.deepEqual(visibleSegments(datasets, 0).map(dataset => dataset.key), [
    'country:A', 'country:C', 'country:B',
  ]);
  assert.deepEqual(visibleSegments(datasets, 1).map(dataset => dataset.key), [
    'country:B', 'country:C', 'country:A',
  ]);
  const last = visibleSegments(datasets, 1).at(-1);
  assert.equal(last.label, 'Country A');
  assert.equal(last.partial[1], true);
  assert.deepEqual(source, original);
});

test('keeps totals and refunds, skips empty segments, and breaks equal-value ties consistently', () => {
  const source = [
    { key: 'trip:B', data: [0, 5, -30, null] },
    { key: 'trip:A', data: [0, 5, -10, 0] },
    { key: 'trip:C', data: [0, 0, -5, 0] },
  ];
  const datasets = orderYearlySegments(source, 4);

  assert.deepEqual(visibleSegments(datasets, 0), []);
  assert.deepEqual(visibleSegments(datasets, 3), []);
  assert.deepEqual(visibleSegments(datasets, 1).map(dataset => dataset.key), ['trip:A', 'trip:B']);
  assert.deepEqual(visibleSegments(datasets, 2).map(dataset => dataset.key), ['trip:C', 'trip:A', 'trip:B']);
  assert.deepEqual([0, 1, 2, 3].map(year => datasets.reduce((total, dataset) => total + dataset.data[year], 0)),
    [0, 10, -45, 0]);
  assert.deepEqual(orderYearlySegments([], 0), []);
});
