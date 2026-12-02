"use client";

import { useCallback, useEffect, useState } from "react";
import { fetchDownloadMetrics, fetchVisitorMetrics, registerVisitor, type GeographicBreakdown } from "../lib/siteMetrics";
import { GeographicBreakdownModal, type GeographicMetricKind } from "./GeographicBreakdownModal";
import type { Dictionary } from "../content";

export function VisitorCounter({ copy, locale }: { copy: Dictionary["visitor"]; locale: string }) {
  const [visitors, setVisitors] = useState<number | null>(null);
  const [downloads, setDownloads] = useState<number | null>(null);
  const [metric, setMetric] = useState<GeographicMetricKind | null>(null);
  const number = new Intl.NumberFormat(locale);

  useEffect(() => {
    let active = true;
    const refresh = () => {
      void fetchVisitorMetrics().then((data) => { if (active) setVisitors(data?.viewEvents ?? null); });
      void fetchDownloadMetrics().then((data) => { if (active) setDownloads(data?.downloadEvents ?? null); });
    };
    void registerVisitor().then(refresh);
    const onPageShow = (event: PageTransitionEvent) => { if (event.persisted) refresh(); };
    window.addEventListener("pageshow", onPageShow);
    window.addEventListener("mecca:profile-download", refresh);
    return () => {
      active = false;
      window.removeEventListener("pageshow", onPageShow);
      window.removeEventListener("mecca:profile-download", refresh);
    };
  }, []);

  const close = useCallback(() => setMetric(null), []);
  const onLoaded = useCallback((data: GeographicBreakdown) => {
    if (metric === "visitors") setVisitors(data.totalRecorded);
    if (metric === "downloads") setDownloads(data.totalRecorded);
  }, [metric]);

  return (
    <section className="visitor-section" aria-label={copy.label}>
      <div className="container visitor-stats">
        {([
          { id: "downloads", value: downloads, label: copy.downloads },
          { id: "visitors", value: visitors, label: copy.label },
        ] as const).map((stat) => (
          <button key={stat.id} className="visitor-stat" type="button" aria-haspopup="dialog" aria-expanded={metric === stat.id} onClick={() => setMetric(stat.id)}>
            <strong>{stat.value === null ? "—" : number.format(stat.value)}</strong>
            <span>{stat.label}</span>
            <small>{copy.details}</small>
          </button>
        ))}
      </div>
      <GeographicBreakdownModal metric={metric} onClose={close} onLoaded={onLoaded} locale={locale} />
    </section>
  );
}
