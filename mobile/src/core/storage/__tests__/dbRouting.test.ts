const memories: unknown[] = [];
jest.mock("expo-sqlite", () => ({
  openDatabaseSync: (name: string) => {
    const d = { name, execSync: jest.fn(), getAllSync: jest.fn(() => []), runSync: jest.fn() };
    if (name === ":memory:") memories.push(d);
    return d;
  },
}));
jest.mock("drizzle-orm/expo-sqlite", () => ({ drizzle: (d: unknown) => ({ source: d }) }));

import { activeDatabase, realDb } from "../db";
import { setScope } from "../../session/scope";

it("routes to the real database unless simulated, with a fresh in-memory one per session", () => {
  setScope({ simulated: false });
  expect(activeDatabase()).toBe(realDb);
  setScope({ simulated: true });
  const first = activeDatabase();
  expect(first).not.toBe(realDb);
  expect(activeDatabase()).toBe(first);
  setScope({ simulated: false });
  setScope({ simulated: true });
  expect(activeDatabase()).not.toBe(first);
  expect(memories).toHaveLength(2);
});
