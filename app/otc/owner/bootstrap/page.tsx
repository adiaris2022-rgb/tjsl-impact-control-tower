"use client";

import { useEffect,useState } from "react";
import { createClient } from "@supabase/supabase-js";

export default function OwnerBootstrapPage() {
  const [message,setMessage] = useState("Menyiapkan bisnis dan outlet pertama…");
  const [failed,setFailed] = useState(false);
  useEffect(()=>{
    let active=true;
    (async()=>{
      try {
        const response=await fetch("/api/supabase-config",{cache:"no-store"});
        const config=await response.json().catch(()=>({}));
        if(!response.ok||!config.url||!config.key) throw new Error("Konfigurasi autentikasi belum tersedia.");
        const supabase=createClient(config.url,config.key);
        const {data:{user},error:userError}=await supabase.auth.getUser();
        if(userError||!user) throw new Error("Sesi terverifikasi tidak ditemukan. Silakan login kembali.");
        const {error}=await supabase.rpc("nortago_bootstrap_first_owner");
        if(error && !error.message.includes("NORTAGO_FIRST_OWNER_ALREADY_INITIALIZED")) throw error;
        if(!active)return;
        window.location.replace("/otc/owner");
      } catch(e) {
        if(!active)return;
        setFailed(true);
        setMessage(e instanceof Error?e.message:"Gagal menyiapkan bisnis pertama.");
      }
    })();
    return()=>{active=false;};
  },[]);
  return <main style={{minHeight:"100vh",display:"grid",placeItems:"center",padding:24,background:"#081116",color:"#f5f7f8",fontFamily:"Arial,sans-serif"}}><section style={{maxWidth:440,padding:28,border:"1px solid #26343b",borderRadius:20,background:"#0e181d"}}><h1 style={{fontSize:26}}>Kopi Empat Sekawan</h1><p style={{lineHeight:1.6,opacity:.8}}>{message}</p>{failed&&<a href="/login?next=%2Fotc%2Fowner" style={{color:"#55d6bd"}}>Kembali ke Login Owner</a>}</section></main>;
}
