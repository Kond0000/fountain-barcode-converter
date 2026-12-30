import { renderLabelCanvas, validateLabelSettings, type LabelPdfEntry } from "./pdf/generateLabels";
import type { LabelElement, LabelSettings } from "../types/label";

export type IpadPrinter = { id: string; name: string };
export type IpadConnection = "lan" | "bluetooth";
export const IPAD_CONNECTION_LABELS: Record<IpadConnection, string> = { lan: "LAN", bluetooth: "Bluetooth" };
export type IpadPrinterState = { connection: IpadConnection; printers: IpadPrinter[]; selectedPrinter: IpadPrinter | null };
export type IpadPrintProgress = { completed: number; total: number; message: string };
export type IpadBridge = { postMessage: (message: Record<string, unknown>) => Promise<unknown> };

function bridge(): IpadBridge | undefined {
  return (typeof window === "undefined" ? undefined : window as unknown as {
    webkit?: { messageHandlers?: { ipad?: IpadBridge } };
  })?.webkit?.messageHandlers?.ipad;
}

export function isIpadApp(): boolean { return Boolean(bridge()); }

export async function callIpad(message: Record<string, unknown>, native = bridge()): Promise<unknown> {
  if (!native) throw new Error("iPad版LABEL PRINTで開いてください。");
  return native.postMessage(message);
}

function isPrinter(value: unknown): value is IpadPrinter {
  if (!value || typeof value !== "object") return false;
  const item = value as Record<string, unknown>;
  return typeof item.id === "string" && item.id.length > 0 && typeof item.name === "string";
}

export function parseIpadPrinterState(value: unknown): IpadPrinterState {
  if (!value || typeof value !== "object") throw new Error("プリンター情報を取得できませんでした。");
  const state = value as Record<string, unknown>;
  if ((state.connection !== "lan" && state.connection !== "bluetooth")
    || !Array.isArray(state.printers) || !state.printers.every(isPrinter)
    || (state.selectedPrinter !== null && !isPrinter(state.selectedPrinter))) {
    throw new Error("プリンター情報の形式が不正です。");
  }
  return { connection: state.connection, printers: state.printers, selectedPrinter: state.selectedPrinter };
}

export function validateIpadPrintEntries(entries: LabelPdfEntry[], settings: LabelSettings): number {
  validateLabelSettings(settings);
  if (settings.widthMm < 15 || settings.widthMm > 72) {
    throw new Error("mC-Label3の印字幅は15〜72mmです。用紙幅80mmの場合も、ラベル横幅は72mm以下に設定してください。");
  }
  let count = 0;
  for (const entry of entries) {
    if (!Number.isInteger(entry.copies) || entry.copies < 0 || entry.copies > 999) {
      throw new Error("印刷枚数は0〜999の整数で指定してください。");
    }
    count += entry.copies;
  }
  if (count < 1 || count > 10_000) throw new Error("1回の印刷枚数は1〜10,000枚にしてください。");
  return count;
}

// Upload one monochrome image per product; copies are expanded on the iPad.
// The native side stages and validates the entire job before sending any paper.
export async function printIpadLabels(
  entries: LabelPdfEntry[], elements: LabelElement[], settings: LabelSettings,
  onProgress: (progress: IpadPrintProgress) => void,
  native = bridge(),
): Promise<void> {
  const total = validateIpadPrintEntries(entries, settings);
  const response = await callIpad({ action: "beginPrint", total }, native) as { jobId?: string };
  if (typeof response?.jobId !== "string") throw new Error("印刷データの準備を開始できませんでした。");
  const jobId = response.jobId;
  try {
    let prepared = 0;
    for (const entry of entries) {
      if (entry.copies === 0) continue;
      onProgress({ completed: 0, total, message: `ラベルを準備中（${prepared}/${total}枚）` });
      const canvas = await renderLabelCanvas(entry.row, elements, settings);
      await callIpad({ action: "addPrintImage", jobId, width: canvas.width, height: canvas.height,
        copies: entry.copies, png: canvas.toDataURL("image/png").split(",")[1] }, native);
      prepared += entry.copies;
    }
    await callIpad({ action: "commitPrint", jobId }, native);
    while (true) {
      const progress = await callIpad({ action: "printStatus", jobId }, native) as
        IpadPrintProgress & { status: "printing" | "completed" | "failed" };
      if (!progress || !["printing", "completed", "failed"].includes(progress.status)
        || !Number.isInteger(progress.completed) || progress.completed < 0 || progress.completed > total
        || progress.total !== total || typeof progress.message !== "string") {
        throw new Error("印刷状況を確認できません。再印刷の前に出力済みラベルを確認してください。");
      }
      onProgress(progress);
      if (progress.status === "failed") throw new Error(progress.message);
      if (progress.status === "completed") return;
      await new Promise((resolve) => setTimeout(resolve, 500));
    }
  } catch (error) {
    // Aborts staging only. A committed job is never retried automatically.
    await callIpad({ action: "discardPrint", jobId }, native).catch(() => undefined);
    throw error;
  }
}

export async function shareIpadFile(url: string, fileName: string): Promise<void> {
  const blob = await (await fetch(url)).blob();
  if (blob.size > 64 * 1024 * 1024) throw new Error("保存ファイルが64MBを超えています。商品を分けて作成してください。");
  const base64 = await new Promise<string>((resolve, reject) => {
    const reader = new FileReader();
    reader.onload = () => resolve(String(reader.result).split(",")[1]);
    reader.onerror = () => reject(new Error("保存ファイルを読み取れませんでした。"));
    reader.readAsDataURL(blob);
  });
  await callIpad({ action: "shareFile", fileName, base64 });
}
