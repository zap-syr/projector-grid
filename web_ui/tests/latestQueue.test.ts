import { expect, test } from 'vitest';

import { LatestQueue } from '../src/lib/logic/latestQueue';

/** A task that runs until the test ends it. */
function task(log: string[], name: string) {
  let end = () => {};
  let fail = () => {};
  const run = () => {
    log.push(name);
    return new Promise<void>((resolve, reject) => {
      end = resolve;
      fail = () => reject(new Error(name));
    });
  };
  return { run, end: () => end(), fail: () => fail() };
}
const turn = async () => {
  for (let i = 0; i < 10; i++) await Promise.resolve();
};

test('one at a time; of those that wait only the last of a key follows, then the other keys', async () => {
  const log: string[] = [];
  const queue = new LatestQueue<string>();
  const [a1, a2, a3, b1, b2] = ['a1', 'a2', 'a3', 'b1', 'b2'].map((n) => task(log, n)) as [
    ReturnType<typeof task>,
    ReturnType<typeof task>,
    ReturnType<typeof task>,
    ReturnType<typeof task>,
    ReturnType<typeof task>,
  ];
  void queue.add('a', a1.run);
  const replaced = queue.add('a', a2.run);
  void queue.add('b', b1.run);
  void queue.add('a', a3.run);
  void queue.add('b', b2.run);
  await turn();
  expect(log).toEqual(['a1']);
  // Its place was taken: it is over without having run.
  await replaced;
  a1.end();
  await turn();
  expect(log).toEqual(['a1', 'a3']);
  a3.end();
  await turn();
  expect(log).toEqual(['a1', 'a3', 'b2']);
  b2.end();
  await turn();
  void queue.add('a', a2.run);
  expect(log.at(-1)).toBe('a2');
});

test('a task that fails lets the next one run', async () => {
  const log: string[] = [];
  const queue = new LatestQueue<string>();
  const [one, two] = [task(log, 'one'), task(log, 'two')];
  const first = queue.add('a', one.run);
  void queue.add('a', two.run);
  one.fail();
  await expect(first).rejects.toThrow('one');
  await turn();
  expect(log).toEqual(['one', 'two']);
});

test('clear drops those that wait, not the one that runs', async () => {
  const log: string[] = [];
  const queue = new LatestQueue<string>();
  const [one, two, three] = [task(log, 'one'), task(log, 'two'), task(log, 'three')];
  void queue.add('a', one.run);
  const dropped = queue.add('a', two.run);
  queue.clear();
  await dropped;
  one.end();
  await turn();
  expect(log).toEqual(['one']);
  void queue.add('a', three.run);
  expect(log).toEqual(['one', 'three']);
});
