import type { Metadata } from "next";
import {notFound} from "next/navigation";
import Storefront from "../../Storefront";
const products=[["the-monogram","The Monogram"],["the-couple","The Couple"],["the-family","The Family"],["mamas-kitchen","Mama's Kitchen"],["arabic-signature","Arabic Signature"],["the-love-letter","The Love Letter"]];
export function generateStaticParams(){return products.map(([slug])=>({slug}));}
export const dynamicParams=false;
export function generateMetadata({params}:{params:{slug:string}}):Metadata{const p=products.find(x=>x[0]===params.slug);return {title:p? p[1]+" | WEYVO Personalized Wooden Boards":"Product not found | WEYVO",description:p?"Personalize "+p[1]+" with your name, size and gift options.":undefined};}
export default function ProductPage({params}:{params:{slug:string}}){const i=products.findIndex(x=>x[0]===params.slug);if(i<0)notFound();return <Storefront key={params.slug} productIndex={i}/>;}
