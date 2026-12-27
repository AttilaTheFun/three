import test from 'node:test';
import assert from 'node:assert/strict';
import { pool } from './GalleryReport.mjs';

const a = {demo: 'terrain', engine: 'Swift', format: 'bgra8unorm', count: 130050, profile: false,
    warm: 2, samples: 3, drawCalls: [2], intervals: [10, 10, 10]};

test('pool raw intervals, including a long frame, before calculating rates and ranks', () => {
    const [swift, js] = pool([a, {...a, engine: 'three.js', format: 'rgba8unorm'},
        {...a, intervals: [25, 25, 40]}]);
    assert.equal(swift.submissionsPerSecond, 50);
    assert.equal(swift.medianMs, 10);
    assert.equal(swift.p95Ms, 40);
    assert.equal(swift.over25ms, 1);
    assert.equal(swift.gpuPasses, null);
    assert.equal(js.frames, 3);
    assert.equal(js.format, 'rgba8unorm');
});

test('profiled runs aggregate raw timings and peak memory independently', () => {
    const p = {...a, profile: true, cpu: [1, 2, 3], gpu: {total: [4, 5, 6]}, memory: {peakBufferBytes: 40}};
    const [swift] = pool([p, {...p, gpu: {total: [3, 3, 3]}, memory: {peakBufferBytes: 32}}]);
    assert.deepEqual(swift.cpuCallback, {medianMs: 2, p95Ms: 3});
    assert.deepEqual(swift.gpuPasses, {medianMs: 3, p95Ms: 6});
    assert.equal(swift.peakBufferBytes, 40);
    assert.equal(swift.wasmLinearBytes, null);
});

test('compare submission gaps to a measured cadence without inferring display drops', () => {
    const runs = [{...a, intervals: [12.5, 16.67, 25]}, {...a, intervals: [8.33, 12.51, 26]}];
    assert.equal(pool(runs)[0].overOneAndHalfPeriods, null);
    assert.equal(pool(runs, 60)[0].overOneAndHalfPeriods, 1);
    assert.equal(pool(runs, 120)[0].overOneAndHalfPeriods, 4);
    assert.equal(pool(runs, 120)[0].over25ms, 1);
    for (const rate of [0, -60, NaN, Infinity, '120']) assert.throws(() => pool(runs, rate));
});

test('use each run’s idle animation clock and preserve the explicit cadence override', () => {
    const fast = {...a, idle: Array(60).fill(1000 / 120), intervals: [10, 16, 30]};
    fast.idle[0] = 80;
    const slow = {...a, idle: Array(60).fill(1000 / 60), intervals: [10, 16, 30]};
    const [report] = pool([fast, slow]);
    assert.deepEqual(report.idleHz.map(Math.round), [120, 60]);
    assert.equal(report.overOneAndHalfPeriods, 3);
    assert.equal(pool([fast, slow], 60)[0].overOneAndHalfPeriods, 2);
    assert.throws(() => pool([a, slow]));
    for (const idle of [null, [], Array(59).fill(10), Array(60).fill(0), Array(60).fill(Infinity)])
        assert.throws(() => pool([{...a, idle}]));
});

test('reject mixed configurations, image comparisons and incomplete measurements', () => {
    for (const change of [{profile:true}, {count:3}, {batch:1}, {adapterInfo:{}}, {format:'rgba8unorm'},
        {userAgent:'other'}, {galleryBuild:'new'}, {image:{}}, {intervals:[4]}, {cpu:[1,2,3]}, {intervals:[1,2,0]},
        {intervals:[1,2,Infinity]}, {trianglesPerFrame:[100,100,100]}]) {
        assert.throws(() => pool([a, {...a, ...change}]));
    }
});
