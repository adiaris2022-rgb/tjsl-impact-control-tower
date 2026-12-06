"use client";

import Link from "next/link";
import { useState } from "react";
import { createClient } from "@supabase/supabase-js";

export default function RegisterOwnerPage() {
  const [email,setEmail] = useState("");
  const [password,setPassword] = useState("");
  const [confirmPassword,setConfirmPassword] = useState("");
  const [error,setError] = useState("");
  const [notice,setNotice] = useState("");
  const [busy,setBusy] = useState(false);

  async function submit(e:React.FormEvent) {
    e.preventDefault(); setError(""); setNotice("");
    if (password.length < 8) { setError("Password minimal 8 karakter."); return; }
    if (password !== confirmPassword) { setError("Konfirmasi password belum sama."); return; }
    setBusy(true);
    try {
      const response = await fetch("/api/supabase-config",{cache:"no-store"});
      const config = await response.json().catch(()=>({}));
      if (!response.ok || !config.url || !config.key) throw new Error("Konfigurasi autentikasi belum tersedia.");
      const supabase = createClient(config.url,config.key);
      const redirectTo = new URL("/auth/callback?next=%2Fotc%2Fowner%2Fbootstrap",window.location.origin).toString();
      const {data,error:signupError} = await supabase.auth.signUp({
        email:email.trim(),
        password,
        options:{emailRedirectTo:redirectTo,data:{business_name:"Kopi Empat Sekawan",outlet_name:"Outlet Utama"}}
      });
      if (signupError) throw signupError;
      if (data.session) {
        const {error:bootstrapError} = await supabase.rpc("nortago_bootstrap_first_owner");
        if (bootstrapError) throw bootstrapError;
        window.location.assign("/otc/owner");
        return;
      }
      setNotice("Pendaftaran diterima. Periksa email untuk verifikasi. Setelah menekan tautan verifikasi, sistem akan membuat bisnis Kopi Empat Sekawan dan Outlet Utama secara otomatis.");
    } catch (cause) {
      setError(cause instanceof Error ? cause.message : "Pendaftaran gagal. Silakan coba kembali.");
    } finally { setBusy(false); }
  }

  return <main style={{minHeight:"100vh",display:"grid",placeItems:"center",padding:24,background:"#081116",color:"#f5f7f8",fontFamily:"Arial,sans-serif"}}>
    <form onSubmit={submit} style={{width:"100%",maxWidth:460,padding:30,border:"1px solid #26343b",borderRadius:22,background:"#0e181d",boxSizing:"border-box"}}>
      <div style={{fontSize:12,letterSpacing:2,fontWeight:700,opacity:.7}}>NORTAGO ORDER · STAGING</div>
      <h1 style={{fontSize:30,margin:"16px 0 8px"}}>Registrasi Owner Pertama</h1>
      <p style={{opacity:.7,lineHeight:1.55}}>Buat akun pemilik untuk menyiapkan bisnis Kopi Empat Sekawan pada lingkungan uji coba.</p>
      <div style={{padding:14,borderRadius:12,background:"#142a2a",marginTop:18}}>
        <b>Kopi Empat Sekawan</b><div style={{fontSize:13,opacity:.75,marginTop:4}}>Outlet awal: Outlet Utama</div>
      </div>
      <label style={{display:"block",marginTop:22,fontSize:13}}>Email Owner</label>
      <input required type="email" autoComplete="email" value={email} onChange={e=>setEmail(e.target.value)} style={{width:"100%",marginTop:8,padding:13,borderRadius:10,border:"1px solid #33434b",background:"#081116",color:"#fff",boxSizing:"border-box"}}/>
      <label style={{display:"block",marginTop:16,fontSize:13}}>Buat password (minimal 8 karakter)</label>
      <input required minLength={8} type="password" autoComplete="new-password" value={password} onChange={e=>setPassword(e.target.value)} style={{width:"100%",marginTop:8,padding:13,borderRadius:10,border:"1px solid #33434b",background:"#081116",color:"#fff",boxSizing:"border-box"}}/>
      <label style={{display:"block",marginTop:16,fontSize:13}}>Ulangi password</label>
      <input required minLength={8} type="password" autoComplete="new-password" value={confirmPassword} onChange={e=>setConfirmPassword(e.target.value)} style={{width:"100%",marginTop:8,padding:13,borderRadius:10,border:"1px solid #33434b",background:"#081116",color:"#fff",boxSizing:"border-box"}}/>
      {error && <div role="alert" style={{marginTop:14,padding:12,borderRadius:10,background:"#35171b",color:"#ffb4bd",fontSize:13}}>{error}</div>}
      {notice && <div role="status" style={{marginTop:14,padding:12,borderRadius:10,background:"#12352d",color:"#b7f3df",fontSize:13,lineHeight:1.5}}>{notice}</div>}
      <button disabled={busy} type="submit" style={{width:"100%",marginTop:20,padding:14,border:0,borderRadius:11,background:"#55d6bd",color:"#081116",fontWeight:700,opacity:busy ? 0.7 : 1}}>{busy?"Memproses…":"Daftarkan Owner Pertama"}</button>
      <Link href="/login?next=%2Fotc%2Fowner" style={{display:"block",marginTop:18,textAlign:"center",color:"#a9c8d3",fontSize:13}}>Sudah punya akun? Login</Link>
      <Link href="/otc" style={{display:"block",marginTop:12,textAlign:"center",color:"#a9c8d3",fontSize:13}}>Kembali ke NORTAGO Order</Link>
    </form>
  </main>;
}
