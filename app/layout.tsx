import type { Metadata } from "next";
import "./styles.css";
export const metadata: Metadata = {title:"WEYVO — More Than a Gift",description:"Personalized wooden boards, thoughtfully engraved for the moments that matter."};
export default function RootLayout({children}:{children:React.ReactNode}) {return <html lang="en"><body>{children}</body></html>;}
