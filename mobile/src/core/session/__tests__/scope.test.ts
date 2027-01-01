import { setScope, currentScope, onScopeChange, registerBeforeScopeChange, prepareScopeChange } from "../scope";

beforeEach(() => setScope({ vehicleId: undefined, simulated: true }));

it("defaults to simulated and ignores unchanged values", () => {
  const fn = jest.fn();
  const off = onScopeChange(fn);
  setScope({ simulated: true });
  expect(fn).not.toHaveBeenCalled();
  setScope({ simulated: false, vehicleId: "a" });
  expect(fn).toHaveBeenCalledWith({ simulated: false, vehicleId: "a" }, { simulated: true, vehicleId: undefined });
  off();
});

it("awaits hooks in order and ignores a hook that throws", async () => {
  const order: number[] = [];
  const offs = [
    registerBeforeScopeChange(async () => { await Promise.resolve(); order.push(1); }),
    registerBeforeScopeChange(async () => { throw new Error("x"); }),
    registerBeforeScopeChange(async () => { order.push(2); }),
  ];
  await prepareScopeChange();
  expect(order).toEqual([1, 2]);
  offs.forEach((o) => o());
  expect(currentScope().simulated).toBe(true);
});
