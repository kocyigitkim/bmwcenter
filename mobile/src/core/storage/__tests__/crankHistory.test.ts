const rows = [
  { id: 1, date: 100 },
  { id: 2, date: 300 },
  { id: 3, date: 200 },
];
jest.mock("drizzle-orm", () => ({ ...jest.requireActual("drizzle-orm"), desc: (c: unknown) => ({ desc: c }) }));
jest.mock("../db", () => {
  const chain = (data: typeof rows) => ({
    from: () => ({
      where: () => ({
        orderBy: (o: { desc?: unknown } | unknown) => ({
          limit: async (n: number) =>
            [...data].sort((a, b) => ((o as { desc?: unknown }).desc ? b.date - a.date : a.date - b.date)).slice(0, n),
        }),
      }),
    }),
  });
  return { db: { select: () => chain(rows) }, realDb: {} };
});

import { maintenanceRepository } from "../maintenanceRepository";

it("returns the newest cranks first, so records past the limit are not the ones hidden", async () => {
  const history = await maintenanceRepository.crankHistory(2);
  expect(history.map((r) => r.id)).toEqual([2, 3]);
});
