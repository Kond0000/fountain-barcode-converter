import { useState, type ReactNode } from "react";
import { isIpadApp, shareIpadFile } from "../lib/ipadPrint";

export function FileSaveLink({ url, fileName, className, children }: {
  url: string; fileName: string; className?: string; children: ReactNode;
}) {
  const [saving, setSaving] = useState(false);
  const [error, setError] = useState("");
  if (!isIpadApp()) return <a href={url} download={fileName} className={className}>{children}</a>;
  return <>
    <button className={className} type="button" disabled={saving} onClick={async () => {
      setSaving(true); setError("");
      try { await shareIpadFile(url, fileName); }
      catch (nextError) { setError(nextError instanceof Error ? nextError.message : String(nextError)); }
      finally { setSaving(false); }
    }}>{saving ? "保存画面を開いています…" : children}</button>
    {error ? <span role="alert">{error}</span> : null}
  </>;
}
