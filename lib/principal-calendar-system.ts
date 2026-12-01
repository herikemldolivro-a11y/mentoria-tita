"use client";

import { createClient } from "@/lib/supabase/client";

export type PrincipalTaxonomyRow = {
  subject_id: string;
  subject_name: string;
  subject_slug: string;
  lesson_id: string;
  lesson_title: string;
  lesson_slug: string;
  lesson_position: number;
  week_number: number;
};

export type PrincipalRevision = {
  id: string;
  lesson_id: string;
  subject_name: string;
  subject_slug: string;
  lesson_title: string;
  lesson_slug: string;
  revision_number: number;
  recommended_for: string;
  scheduled_for: string | null;
  status: "draft" | "scheduled" | "completed";
  completed_at: string | null;
  notes?: string | null;
};

export type PrincipalLeveling = {
  id: string;
  lesson_id: string;
  leveling_number: number;
  recommended_for: string;
  scheduled_for: string | null;
  status: "draft" | "scheduled" | "in_progress" | "completed";
  completed_at: string | null;
  lesson_title: string;
  lesson_slug: string;
  subject_name: string;
  subject_slug: string;
  source_completed: boolean;
  attempt_id: string | null;
  daily_limit_base_date: string | null;
  daily_limit_shifted: boolean;
  daily_limit_shifted_from: string | null;
};

export type PrincipalNotebookReview = {
  id: string;
  notebook_id: string;
  revision_id: string;
  lesson_id: string;
  review_number: number;
  recommended_for: string;
  scheduled_for: string;
  status: "scheduled" | "completed";
  completed_at: string | null;
  lesson_title: string;
  lesson_slug: string;
  subject_name: string;
  subject_slug: string;
  card_count: number;
};

export type LevelingDailyLimitInfo = {
  limit: number;
  today_count: number;
  shifted_total: number;
  message: string | null;
};

export type DesafioTitaCalendarEntry = {
  day_no: number;
  scheduled_for: string;
  completed: boolean;
  completed_at: string | null;
  card_count?: number;
};

export type DesafioTitaCalendar = {
  reviews: DesafioTitaCalendarEntry[];
  notebooks: DesafioTitaCalendarEntry[];
};

export type PrincipalCalendarHub = {
  taxonomy: PrincipalTaxonomyRow[];
  revisions: PrincipalRevision[];
  levelings: PrincipalLeveling[];
  notebooks: PrincipalNotebookReview[];
  leveling_daily_limit: LevelingDailyLimitInfo;
  desafio_tita: DesafioTitaCalendar;
};

export async function loadPrincipalCalendarHub() {
  const supabase = createClient();
  const { data, error } = await supabase.rpc("get_principal_calendar_hub");
  if (error) throw error;
  const result = data as Partial<PrincipalCalendarHub> | null;
  return {
    taxonomy: result?.taxonomy ?? [],
    revisions: result?.revisions ?? [],
    levelings: result?.levelings ?? [],
    leveling_daily_limit: result?.leveling_daily_limit ?? { limit: 5, today_count: 0, shifted_total: 0, message: null },
    notebooks: result?.notebooks ?? [],
    desafio_tita: {
      reviews: result?.desafio_tita?.reviews ?? [],
      notebooks: result?.desafio_tita?.notebooks ?? [],
    },
  } satisfies PrincipalCalendarHub;
}

export async function createPrincipalRevision(input: { lessonId: string; revisionNumber: number; date: string; notes?: string }) {
  const supabase = createClient();
  const { data, error } = await supabase.rpc("create_or_schedule_principal_revision", {
    p_lesson_id: input.lessonId,
    p_revision_number: input.revisionNumber,
    p_date: input.date,
  });
  if (error) throw error;

  const revision = data as PrincipalRevision;
  if (input.notes !== undefined) {
    const normalizedNotes = input.notes.trim().slice(0, 2000);
    const { data: updated, error: updateError } = await supabase
      .from("user_revisions")
      .update({ notes: normalizedNotes || null, updated_at: new Date().toISOString() })
      .eq("id", revision.id)
      .select("*")
      .single();
    if (updateError) throw updateError;
    return updated as PrincipalRevision;
  }

  return revision;
}

export async function reschedulePrincipalRevision(revisionId: string, date: string) {
  const supabase = createClient();
  const { data, error } = await supabase.rpc("set_principal_revision_schedule", {
    p_revision_id: revisionId,
    p_date: date,
  });
  if (error) throw error;
  return data as PrincipalRevision;
}

export async function startPrincipalLeveling(levelingId: string, signal?: AbortSignal) {
  const supabase = createClient();
  let request = supabase.rpc("start_leveling_calendar_attempt", { p_leveling_id: levelingId });
  if (signal) request = request.abortSignal(signal);
  const { data, error } = await request;
  if (error) throw error;
  return data as {
    ok: boolean;
    reason?: "revision_required" | "no_questions" | "insufficient_questions" | "not_scheduled";
    required_revision?: number;
    attempt_id?: string | null;
    continued?: boolean;
    completed?: boolean;
    level?: number;
    available_count?: number;
  };
}

export async function startPrincipalLevelingFromCalendar(levelingId: string, signal?: AbortSignal) {
  const supabase = createClient();
  let request = supabase.rpc("start_leveling_calendar_attempt_unlocked", { p_leveling_id: levelingId });
  if (signal) request = request.abortSignal(signal);
  const { data, error } = await request;
  if (error) throw error;
  return data as Awaited<ReturnType<typeof startPrincipalLeveling>>;
}
