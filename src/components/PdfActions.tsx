import { LockIcon } from "./Icons";
import type { PdfDownload } from "../lib/pdf/generateLabels";
import { FileSaveLink } from "./FileSaveLink";

type PdfActionsProps = {
  selectedCount: number;
  totalPages: number;
  labelWidthMm: number;
  disabled: boolean;
  downloads: PdfDownload[];
  loading: boolean;
  previewLoading: boolean;
  macAvailable: boolean;
  runningInMacApp: boolean;
  runningInIpadApp?: boolean;
  printProgressMessage?: string;
  macLoading: boolean;
  macPrintReady: boolean;
  macPrintBlockedReason?: string;
  appName: string;
  pdfTitle: string;
  onPdfTitleChange: (value: string) => void;
  onGenerate: () => void;
  onPreview: () => void;
  onMacPrint: () => void;
};

export function PdfActions({
  selectedCount,
  totalPages,
  labelWidthMm,
  disabled,
  downloads,
  loading,
  previewLoading,
  macAvailable,
  runningInMacApp,
  runningInIpadApp = false,
  printProgressMessage,
  macLoading,
  macPrintReady,
  macPrintBlockedReason,
  appName,
  pdfTitle,
  onPdfTitleChange,
  onGenerate,
  onPreview,
  onMacPrint,
}: PdfActionsProps) {
  const busy = loading || previewLoading || macLoading;
  return (
    <footer className="pdf-actions">
      <div className="pdf-actions-inner">
        <div className="pdf-action-context">
          <div className="pdf-summary">
            <span>選択中 <strong>{selectedCount}</strong> 件</span>
            <span>ラベル <strong>{labelWidthMm}</strong> mm × 高さ自動</span>
            <span>合計 <strong>{totalPages}</strong> ページ</span>
          </div>
          <label className="pdf-title-control">
            <span>PDFタイトル</span>
            <input
              type="text"
              value={pdfTitle}
              maxLength={60}
              placeholder="例：秋冬商品一覧"
              onChange={(event) => onPdfTitleChange(event.target.value)}
            />
          </label>
          <div className="privacy-note"><LockIcon />データはこの端末内だけで処理されます</div>
        </div>
        <div className="pdf-action-buttons">
          <div className={`pdf-save-controls ${downloads.length > 0 && !loading ? "is-ready" : ""}`}>
            {loading ? (
              <button className="save-pdf-button" type="button" disabled>PDFをZIPにまとめています…</button>
            ) : downloads.length > 0 ? (
              <>
                <FileSaveLink className="save-pdf-button download-button" url={downloads[0].url} fileName={downloads[0].fileName}>PDF ZIPを保存</FileSaveLink>
                <button className="preview-pdf-button" type="button" disabled={busy} onClick={onPreview}>PDFを確認</button>
                <button className="regenerate-button" type="button" disabled={disabled || busy} onClick={onGenerate}>再作成</button>
              </>
            ) : (
              <>
                <button className="preview-pdf-button" type="button" disabled={disabled || busy} onClick={onPreview}>
                  {previewLoading ? "PDF作成中…" : "PDFを確認"}
                </button>
                <button className="save-pdf-button" type="button" disabled={disabled || busy} onClick={onGenerate}>PDFをZIPで保存</button>
              </>
            )}
          </div>
          <button
            className="mac-print-button"
            type="button"
            disabled={disabled || busy || !macAvailable || (runningInMacApp && !macPrintReady)}
            onClick={onMacPrint}
          >
            {macLoading ? "印刷処理中…" : "mC-Label3で印刷"}
          </button>
          <p className={`shortcut-note ${macAvailable && (!runningInMacApp || macPrintReady) ? "" : "is-unavailable"}`}>
            {runningInIpadApp
              ? macLoading ? printProgressMessage || "ラベルを準備しています…"
                : macPrintReady ? "保存した接続方式と印刷先へ直接印刷します。印刷中はアプリを開いたままにしてください。"
                  : <>{macPrintBlockedReason ?? "接続確認が必要です"}。画面上部で印刷先を選び、「接続確認」を押してください。</>
              : macAvailable
              ? runningInMacApp
                ? macPrintReady
                  ? <>高さが違うラベルも、保存した印刷先へ1ページずつ直接送信します。</>
                  : <>{macPrintBlockedReason ?? "プリンターを確認中です"}。画面上部のプリンター診断を確認してください。</>
                : <>高さが違うラベルも1ページずつ印刷します。「{appName}」に保存した印刷先を使用します。</>
              : <>mC-Label3への直接印刷はMac版・iPad版アプリで利用できます。PDF保存は引き続き利用できます。</>}
          </p>
        </div>
      </div>
    </footer>
  );
}
