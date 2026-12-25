import { notFound } from "next/navigation";
import { PAGES } from "./content";

type Params = Promise<{ slug: string }>;

export default async function LegalPage({ params }: { params: Params }) {
  const { slug } = await params;
  const page = PAGES[slug];
  if (!page) notFound();
  return (
    <article className="mx-auto flex w-full max-w-[760px] flex-col gap-4 rounded-2xl border border-line bg-surface p-8">
      <h1 className="m-0 text-[28px] font-black">{page.title}</h1>
      <p className="m-0 whitespace-pre-line text-body">{page.body}</p>
    </article>
  );
}
