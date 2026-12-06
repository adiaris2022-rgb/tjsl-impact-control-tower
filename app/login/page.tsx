"use client";

import { useState } from "react";
import { createClient } from "@supabase/supabase-js";

export default function LoginPage() {
  const [email,setEmail] = useState("");
  const [password,setPassword] = useState("");
  const [error,setError] = useState("");
  const [busy,setBusy] = useState(false);

  async function login(e:React.FormEvent) {
    e.preventDefault();
    setBusy(true);
    setError("");
    try {
      const configResponse = await fetch("/api/supabase-config", {
        cache: "no-store",
        signal: AbortSignal.timeout(10000),
      });
      if (!configResponse.ok) {
        throw new Error("Konfigurasi Supabase belum tersedia di server aplikasi.");
      }

      const config = await configResponse.json();
      if (!config.url || !config.key) {
        throw new Error("Konfigurasi Supabase belum tersedia di aplikasi.");
      }

      // Use the same Supabase JS browser storage as the OTC Owner pages.
      // This ensures the authenticated session is visible to /otc/owner.
      const supabase = createClient(config.url, config.key);
      const result = await Promise.race([
        supabase.auth.signInWithPassword({ email: email.trim(), password }),
        new Promise<never>((_, reject) =>
          setTimeout(() => reject(new Error("Koneksi ke layanan login terlalu lama. Silakan coba lagi.")), 15000)
        )
      ]);

      if (result.error) {
        setError("Email atau password tidak valid.");
        setBusy(false);
        return;
      }

      const requestedNext = new URLSearchParams(window.location.search).get("next") || "/otc/owner";
      const safeNext = requestedNext.startsWith("/") && !requestedNext.startsWith("//")
        ? requestedNext
        : "/otc/owner";
      window.location.assign(safeNext);
    } catch (err) {
      setError(err instanceof Error ? err.message : "Login gagal. Silakan coba lagi.");
      setBusy(false);
    }
  }

  return (
    <main style={{minHeight:"100vh",display:"grid",placeItems:"center",padding:"24px",background:"#081116",color:"#f5f7f8",fontFamily:"Arial,sans-serif"}}>
      <form onSubmit={login} style={{width:"100%",maxWidth:"430px",padding:"32px",border:"1px solid #26343b",borderRadius:"22px",background:"#0e181d",boxSizing:"border-box"}}>
        <div style={{fontSize:"12px",letterSpacing:"2px",fontWeight:700,opacity:.7}}>NORTAGO ORDER</div>
        <h1 style={{fontSize:"32px",margin:"16px 0 8px"}}>Login Owner</h1>
        <p style={{opacity:.65,lineHeight:1.5}}>Masuk untuk mengelola bisnis, outlet, katalog, pesanan, dan laporan penjualan.</p>
        <label style={{display:"block",marginTop:"24px",fontSize:"13px"}}>Email</label>
        <input required type="email" autoComplete="username" value={email} onChange={e=>setEmail(e.target.value)} style={{width:"100%",marginTop:"8px",padding:"13px",borderRadius:"10px",border:"1px solid #33434b",background:"#081116",color:"#fff",boxSizing:"border-box"}} />
        <label style={{display:"block",marginTop:"16px",fontSize:"13px"}}>Password</label>
        <input required type="password" autoComplete="current-password" value={password} onChange={e=>setPassword(e.target.value)} style={{width:"100%",marginTop:"8px",padding:"13px",borderRadius:"10px",border:"1px solid #33434b",background:"#081116",color:"#fff",boxSizing:"border-box"}} />
        {error && <div role="alert" style={{marginTop:"14px",padding:"12px",borderRadius:"10px",background:"#35171b",color:"#ffb4bd",fontSize:"13px"}}>{error}</div>}
        <button disabled={busy} type="submit" style={{width:"100%",marginTop:"20px",padding:"14px",border:0,borderRadius:"11px",background:"#55d6bd",color:"#081116",fontWeight:700,opacity:busy ? 0.7 : 1}}>{busy ? "Memproses…" : "Masuk ke Owner Dashboard"}</button>
        <a href="/reset-password" style={{display:"block",marginTop:"18px",textAlign:"center",color:"#a9c8d3",fontSize:"13px"}}>Lupa password?</a>
        <a href="/otc" style={{display:"block",marginTop:"12px",textAlign:"center",color:"#a9c8d3",fontSize:"13px"}}>Kembali ke NORTAGO Order</a>
      </form>
    </main>
  );
}
