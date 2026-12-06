"use client";

import { useEffect,useState } from "react";
import { useSearchParams } from "next/navigation";
import { createClient } from "@supabase/supabase-js";

export default function OwnerEmailConfirmPage() {
  const params=useSearchParams();
  const [message,setMessage]=useState("Memverifikasi email dan menyiapkan bisnis…");
  const [failed,setFailed]=useState(false);
  useEffect(()=>{
    let active=true;
    (async()=>{
      try {
        const code=params.get("code");
        if(!code) throw new Error("Kode verifikasi tidak ditemukan. Buka tautan dari email pendaftaran terbaru.");
        const response=await fetch("/api/supabase-config",{cache:"no-store"});
        const config=await response.json().catch(()=>({}));
        if(!response.ok||!config.url||!config.key) throw new Error("Konfigurasi autentikasi belum tersedia.");
        const supabase=createClient(config.url,config.key);
        const {error:exchangeError}=await supabase.auth.exchangeCodeForSession(code);
        if(exchangeError) throw exchangeError;
        const {data:{user},error:userError}=await supabase.auth.getUser();
        if(userError||!user) throw new Error("Verifikasi berhasil, tetapi sesi login belum terbentuk.");
        const {error:bootstrapError}=await supabase.rpc("nortago_bootstrap_first_owner");
        if(bootstrapError) throw bootstrapError;
        if(active) window.location.replace("/otc/owner");
      } catch(e) {
        if(!active)return;
        setFailed(true);
        setMessage(e instanceof Error?e.message:"Verifikasi gagal. Silakan ulangi proses registrasi.");
      }
    })();
    return()=>{active=false;};
  },[params]);
  return <main style={{minHeight:"100vh",display:"grid",placeItems:"center",padding:24,background:"#081116",color:"#f5f7f8",fontFamily:"Arial,sans-serif"}}><section style={{maxWidth:440,padding:28,border:"1px solid #26343b",borderRadius:20,background:"#0e181d"}}><h1 style={{fontSize:26}}>Kopi Empat Sekawan</h1><p style={{lineHeight:1.6,opacity:.8}}>{message}</p>{failed&&<a href="/register" style={{color:"#55d6bd"}}>Kembali ke Registrasi Owner</a>}</section></main>;
}
