import { useEffect, useState } from "react";
import { callIpad, IPAD_CONNECTION_LABELS, parseIpadPrinterState, type IpadConnection, type IpadPrinterState } from "../lib/ipadPrint";
import type { MacPrinterReadiness } from "../lib/macPrinterSettings";

function connectionHelp(connection: IpadConnection): string {
  return connection === "lan"
    ? "USB-CのLANアダプターを使い、iPadとプリンターを同じLANに接続して検索してください。ローカルネットワークの利用も許可してください。"
    : "iPadの「設定」→「Bluetooth」でmC-Label3を接続してから検索してください。";
}

export function IpadPrinterSettings({ onReadinessChange, busy }: {
  onReadinessChange: (readiness: MacPrinterReadiness) => void; busy: boolean;
}) {
  const [state, setState] = useState<IpadPrinterState>({ connection: "bluetooth", printers: [], selectedPrinter: null });
  const [working, setWorking] = useState(true);
  const [ready, setReady] = useState(false);
  const [detail, setDetail] = useState(connectionHelp("bluetooth"));

  useEffect(() => {
    let active = true;
    callIpad({ action: "printers" }).then((value) => {
      if (active) {
        const next = parseIpadPrinterState(value);
        setState(next);
        setDetail(connectionHelp(next.connection));
      }
    }).catch((error: unknown) => { if (active) setDetail(String(error)); })
      .finally(() => { if (active) setWorking(false); });
    return () => { active = false; };
  }, []);

  useEffect(() => {
    onReadinessChange({ canPrint: ready && !working && !busy, status: working ? "checking" : ready ? "ready" : "warning",
      summary: working ? "接続を確認中" : ready ? "印刷できます" : "接続確認が必要です", detail });
  }, [ready, working, busy, detail, onReadinessChange]);

  const perform = async (action: "discoverPrinters" | "selectPrinter" | "checkPrinter" | "setConnection", fields: Record<string, unknown> = {}) => {
    setWorking(true);
    setReady(false);
    try {
      const value = await callIpad({ action, ...fields });
      if (action === "checkPrinter") {
        if (!value || typeof value !== "object" || !("ready" in value) || value.ready !== true
          || !("connection" in value) || value.connection !== state.connection) {
          throw new Error("接続方式を確認できませんでした。接続確認をやり直してください。");
        }
        setReady(true);
        setDetail(`${IPAD_CONNECTION_LABELS[state.connection]}で接続できました。印刷時にも接続と用紙の状態を確認します。`);
      } else {
        const next = parseIpadPrinterState(value);
        setState(next);
        setDetail(action === "setConnection" ? connectionHelp(next.connection)
          : action === "selectPrinter" ? "印刷先を保存しました。「接続確認」を押してください。"
          : next.printers.length ? "印刷先を選び、「接続確認」を押してください。"
            : `mC-Label3が見つかりません。電源を確認してください。${connectionHelp(next.connection)}`);
      }
    } catch (error) {
      setDetail(error instanceof Error ? error.message : String(error));
    } finally { setWorking(false); }
  };

  const printers = state.selectedPrinter && !state.printers.some((p) => p.id === state.selectedPrinter?.id)
    ? [state.selectedPrinter, ...state.printers] : state.printers;
  return (
    <section className="printer-settings-panel ipad-printer-settings" aria-label="iPad印刷設定">
      <div className="printer-settings-heading">
        <label htmlFor="ipad-printer">印刷先プリンター · {IPAD_CONNECTION_LABELS[state.connection]}</label>
        <span className={`printer-status-badge is-${ready ? "ready" : "warning"}`} role="status">
          {working ? "確認中…" : ready ? "印刷できます" : "接続確認が必要"}
        </span>
      </div>
      <div className="ipad-connection-control">
        <label htmlFor="ipad-connection">接続方式</label>
        <select id="ipad-connection" value={state.connection} disabled={working || busy}
          onChange={(event) => void perform("setConnection", { connection: event.target.value })}>
          <option value="bluetooth">Bluetooth（USB-Cは充電）</option>
          <option value="lan">有線LAN（USB-C→LANアダプター）</option>
        </select>
      </div>
      <div className="ipad-printer-controls">
        <select id="ipad-printer" value={state.selectedPrinter?.id ?? ""} disabled={working || busy}
          onChange={(event) => void perform("selectPrinter", { id: event.target.value })}>
          <option value="">印刷先を選択</option>
          {printers.map((printer) => <option key={printer.id} value={printer.id}>{printer.name}</option>)}
        </select>
        <button className="printer-refresh-button" type="button" disabled={working || busy} onClick={() => void perform("discoverPrinters")}>検索</button>
        <button className="printer-refresh-button" type="button" disabled={working || busy || !state.selectedPrinter}
          onClick={() => void perform("checkPrinter")}>接続確認</button>
      </div>
      {state.connection === "bluetooth" && (
        <p className="ipad-printer-detail">USB-Cは充電用、印刷はBluetoothです。プリンターのUSB-C機能を「給電専用」に設定してください。</p>
      )}
      <p className="ipad-printer-detail" aria-live="polite">{detail}</p>
    </section>
  );
}
