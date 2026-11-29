import {NextResponse} from "next/server";
import {createClient} from "@supabase/supabase-js";
export const runtime="nodejs";
export async function POST(req:Request){
 const url=process.env.NEXT_PUBLIC_SUPABASE_URL,secret=process.env.SUPABASE_SERVICE_ROLE_KEY;
 if(process.env.WEYVO_CHECKOUT_ENABLED!=="true"||!url||!secret)return NextResponse.json({error:"Checkout is not available yet."},{status:503});
 try{
  const raw=await req.text();
  if(raw.length>18000)return NextResponse.json({error:"Invalid order."},{status:400});
  const x=JSON.parse(raw);
  if(!x||typeof x!=="object"||!Number.isSafeInteger(x.expected_total)||x.expected_total<0||!Array.isArray(x.items)||x.items.length<1||x.items.length>12||
   ![x.request_id,x.name,x.phone,x.governorate,x.address].every(y=>typeof y==="string")||
   !/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(x.request_id)||
   x.items.some((i:any)=>!i||typeof i.slug!=="string"||!["medium","large"].includes(i.size)||!Number.isInteger(i.quantity)||i.quantity<1||i.quantity>20||typeof i.engraving!=="string"||typeof i.back_engraving!=="string"||typeof i.gift_box!=="boolean"))return NextResponse.json({error:"Please check your order details."},{status:400});
  const db=createClient(url,secret,{auth:{persistSession:false,autoRefreshToken:false}});
  const {data,error}=await db.rpc("wood_checkout",{p_request:x.request_id,p_name:x.name,p_phone:x.phone.replace(/\s/g,""),p_governorate:x.governorate,p_address:x.address,p_items:x.items,p_expected_total:x.expected_total});
  if(error){const messages:Record<string,string>={PRICE_CHANGED:"Price has changed. Refresh your cart and try again.",OUT_OF_STOCK:"One of your selected products is unavailable.",CHECKOUT_DISABLED:"Checkout is not available yet.",RATE_LIMIT:"Too many recent orders. Please try again later.",INVALID_ORDER:"Please check your contact details.",INVALID_ITEM:"Please check your personalized items.",UNAVAILABLE_PRODUCT:"This product is unavailable."};return NextResponse.json({error:messages[error.message]||"Unable to place the order."},{status:error.message==="RATE_LIMIT"?429:400});}
  return NextResponse.json({order:data},{status:201,headers:{"Cache-Control":"no-store"}});
 }catch{return NextResponse.json({error:"Unable to process your order."},{status:400});}
}
