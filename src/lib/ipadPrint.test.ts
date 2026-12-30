import { beforeEach, describe, expect, it, vi } from "vitest";
import { DEFAULT_LABEL_SETTINGS } from "../types/label";
import { parseIpadPrinterState, printIpadLabels, validateIpadPrintEntries, type IpadBridge } from "./ipadPrint";
import { renderLabelCanvas } from "./pdf/generateLabels";

vi.mock("./pdf/generateLabels", async (original) => ({
  ...await original<typeof import("./pdf/generateLabels")>(),
  renderLabelCanvas: vi.fn(async () => ({ width: 464, height: 240, toDataURL: () => "data:image/png;base64,cG5n" })),
}));

const entries = [{ row: { code: "123" }, copies: 2 }, { row: { code: "456" }, copies: 1 }];
function fakeBridge(failAt?: string): IpadBridge {
  return { postMessage: vi.fn(async (message) => {
    if (message.action === failAt) throw new Error("送信を確認できません。用紙を確認してください。");
    if (message.action === "beginPrint") return { jobId: "job-1" };
    if (message.action === "printStatus") return { status: "completed", completed: 3, total: 3, message: "3枚送信済み" };
    return { accepted: true };
  }) };
}
beforeEach(() => vi.clearAllMocks());

describe("iPad direct printing", () => {
  it("stages one image per product with exact dot dimensions, then commits once", async () => {
    const native = fakeBridge();
    const progress = vi.fn();
    await printIpadLabels(entries, [], DEFAULT_LABEL_SETTINGS, progress, native);
    const messages = vi.mocked(native.postMessage).mock.calls.map(([message]) => message);
    expect(messages.map((message) => message.action)).toEqual([
      "beginPrint", "addPrintImage", "addPrintImage", "commitPrint", "printStatus",
    ]);
    expect(messages[1]).toMatchObject({ width: 464, height: 240, copies: 2, png: "cG5n" });
    expect(messages[2].copies).toBe(1);
    expect(progress).toHaveBeenLastCalledWith(expect.objectContaining({ completed: 3, total: 3 }));
  });

  it("never commits an incomplete upload and discards its staged files", async () => {
    const native = fakeBridge("addPrintImage");
    await expect(printIpadLabels(entries, [], DEFAULT_LABEL_SETTINGS, vi.fn(), native)).rejects.toThrow("用紙を確認");
    expect(vi.mocked(native.postMessage).mock.calls.map(([message]) => message.action)).toEqual([
      "beginPrint", "addPrintImage", "discardPrint",
    ]);
  });

  it("does not retry an uncertain commit", async () => {
    const native = fakeBridge("commitPrint");
    await expect(printIpadLabels(entries, [], DEFAULT_LABEL_SETTINGS, vi.fn(), native)).rejects.toThrow();
    expect(vi.mocked(native.postMessage).mock.calls.filter(([message]) => message.action === "commitPrint")).toHaveLength(1);
  });

  it("rejects zero, fractional or excessive counts before contacting the printer", async () => {
    const native = fakeBridge();
    for (const copies of [0, -1, 1.5, 1000, NaN]) {
      await expect(printIpadLabels([{ row: {}, copies }], [], DEFAULT_LABEL_SETTINGS, vi.fn(), native)).rejects.toThrow();
    }
    expect(native.postMessage).not.toHaveBeenCalled();
    expect(renderLabelCanvas).not.toHaveBeenCalled();
    expect(() => validateIpadPrintEntries(Array.from({ length: 11 }, () => ({ row: {}, copies: 999 })), DEFAULT_LABEL_SETTINGS)).toThrow();
  });

  it("keeps the SDK from silently scaling an oversized barcode", () => {
    expect(() => validateIpadPrintEntries(entries, { ...DEFAULT_LABEL_SETTINGS, widthMm: 80 })).toThrow("72mm以下");
    expect(() => validateIpadPrintEntries(entries, { ...DEFAULT_LABEL_SETTINGS, widthMm: 14 })).toThrow("15〜72mm");
    expect(validateIpadPrintEntries(entries, { ...DEFAULT_LABEL_SETTINGS, widthMm: 72 })).toBe(3);
  });

  it("reports partial failures and never starts a replacement job", async () => {
    const native = fakeBridge();
    const original = native.postMessage;
    native.postMessage = vi.fn(async (message) => message.action === "printStatus"
      ? { status: "failed", completed: 1, total: 3, message: "1枚送信済み。次の1枚は結果不明です。" }
      : original(message));
    await expect(printIpadLabels(entries, [], DEFAULT_LABEL_SETTINGS, vi.fn(), native)).rejects.toThrow("結果不明");
    expect(vi.mocked(native.postMessage).mock.calls.filter(([message]) => message.action === "beginPrint")).toHaveLength(1);
  });
});

describe("iPad printer selection", () => {
  it("accepts a stored printer even when discovery has not run", () => {
    expect(parseIpadPrinterState({ connection: "bluetooth", printers: [], selectedPrinter: { id: "BT:123", name: "mC-Label3" } }).selectedPrinter?.id).toBe("BT:123");
  });
  it("rejects malformed bridge replies", () => {
    expect(() => parseIpadPrinterState({ printers: [{ id: 1 }], selectedPrinter: null })).toThrow();
    expect(() => parseIpadPrinterState({ printers: [] })).toThrow();
  });
  it("accepts LAN settings without borrowing a Bluetooth printer", () => {
    expect(parseIpadPrinterState({ connection: "lan", printers: [], selectedPrinter: null })).toEqual({
      connection: "lan", printers: [], selectedPrinter: null,
    });
  });
  it("rejects an unsupported USB mode or a missing connection", () => {
    expect(() => parseIpadPrinterState({ connection: "usb", printers: [], selectedPrinter: null })).toThrow();
    expect(() => parseIpadPrinterState({ printers: [], selectedPrinter: null })).toThrow();
  });
});
