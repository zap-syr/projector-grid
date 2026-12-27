import { readFileSync } from 'node:fs';
import { resolve } from 'node:path';

import { render, screen } from '@testing-library/svelte';
import { expect, test } from 'vitest';

import type { Config, Problem, Projector } from '../src/lib/api/types';
import ProjectorDetails from '../src/lib/components/details/ProjectorDetails.svelte';

const fixture = <T>(name: string): T =>
  JSON.parse(
    readFileSync(resolve(import.meta.dirname, `../../test/fixtures/api/${name}.json`), 'utf8'),
  ) as T;

const base = fixture<Projector[]>('projectors')[0] as Projector;

const fan = (code: string): Problem => ({
  level: 'error',
  kind: 'projectorError',
  badge: `Error ${code}`,
  title: 'Fan error',
  value: code,
  flag: code,
  since: null,
});

/** A projector that needs a look for [problems]. */
const having = (...problems: Problem[]): Projector => ({
  ...base,
  status: { ...base.status, level: 'error', problems },
});

/** The value of every row titled *Fan error*. */
const codes = () =>
  screen.queryAllByText('Fan error').map((k) => k.parentElement?.querySelector('b')?.textContent);

test('errors with the same name each have their own row', async () => {
  const props = {
    config: fixture<Config>('config'),
    groups: new Map(),
    patternLabel: (c: string) => c,
    placement: 'panel' as const,
    onclose: () => {},
  };
  const { rerender } = render(ProjectorDetails, {
    ...props,
    p: having(fan('F305'), fan('F306')),
  });
  expect(codes()).toEqual(['F305', 'F306']);

  // Two that read the same in every field, then fewer, then none.
  await rerender({ ...props, p: having(fan('F305'), fan('F306'), fan('F306')) });
  expect(codes()).toEqual(['F305', 'F306', 'F306']);
  await rerender({ ...props, p: having(fan('F306')) });
  expect(codes()).toEqual(['F306']);
  await rerender({ ...props, p: having() });
  expect(codes()).toEqual([]);
});
