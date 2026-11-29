import {NextResponse} from "next/server";
import {createClient} from "@supabase/supabase-js";
export const dynamic="force-dynamic";
export async function POST(req:Request){
 const url=process.env.NEXT_PUBLIC_SUPABASE_URL,key=process.env.SUPABASE_SERVICE_ROLE_KEY;
 if(!url||!key)return NextResponse.json({error:"Tracking unavailable."},{status:503});
 try{const {token}=await req.json();if(typeof token!=="string"||!/^[a-f0-9-]{36}$/i.test(token))return NextResponse.json({error:"Invalid tracking code."},{status:400});
 const db=createClient(url,key,{auth:{persistSession:false,autoRefreshToken:false}});
 const {data,error}=await db.from("wood_orders").select("id,created_at,status,total").eq("tracking_token",token).maybeSingle();
 if(error||!data)return NextResponse.json({error:"Order not found."},{status:404});
 return NextResponse.json({order:data},{headers:{"Cache-Control":"no-store"}});
 }catch{return NextResponse.json({error:"Tracking unavailable."},{status:400});}
}
