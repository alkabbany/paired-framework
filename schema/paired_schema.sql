-- ============================================================
-- PAIRED Framework — Database Schema
-- PostgreSQL / Supabase
--
-- Reconstructed from extension/background/service-worker.js
-- Run this in the Supabase SQL Editor for a fresh project.
-- Auth is handled by Supabase Auth (auth.users); the tables
-- below live in the public schema and reference auth.users.
--
-- IMPORTANT: Enable Row Level Security (RLS) on both tables
-- after running this script. Sample policies are included
-- at the bottom of this file.
-- ============================================================


-- ------------------------------------------------------------
-- Table: projects
-- One row per AI conversation a researcher has registered.
-- ------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.projects (
    id               uuid          PRIMARY KEY DEFAULT gen_random_uuid(),
    user_id          uuid          NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
    conversation_id  text          NOT NULL,          -- platform-native conversation ID
    platform         text          NOT NULL,          -- 'claude' | 'chatgpt' | 'gemini'
    title            text          NOT NULL,          -- researcher-supplied project title
    last_captured_at timestamptz,                     -- updated on each entry capture
    created_at       timestamptz   NOT NULL DEFAULT now(),

    CONSTRAINT projects_conversation_platform_unique
        UNIQUE (conversation_id, platform, user_id)
);

-- Index for the per-user project lookups the extension performs
CREATE INDEX IF NOT EXISTS projects_user_id_idx
    ON public.projects (user_id);

CREATE INDEX IF NOT EXISTS projects_conversation_id_idx
    ON public.projects (conversation_id);


-- ------------------------------------------------------------
-- Table: entries
-- One row per PAIRED micro-log entry (a decision point).
-- ------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.entries (
    id                uuid        PRIMARY KEY DEFAULT gen_random_uuid(),
    project_id        uuid        NOT NULL REFERENCES public.projects(id) ON DELETE CASCADE,

    -- PAIRED three-field micro-log
    stage             text        NOT NULL,  -- 'Ideation'|'Design'|'Execution'|'Reporting'
    role_label        text        NOT NULL,  -- see six-role taxonomy below
    artifact_adopted  text        NOT NULL,  -- free text: what the researcher adopted
    human_judgment    text        NOT NULL DEFAULT '',  -- researcher's annotation

    -- Provenance flags
    ai_suggested      boolean     NOT NULL DEFAULT true,   -- proposed by PAIRED Logger?
    researcher_edited boolean     NOT NULL DEFAULT false,  -- edited after AI suggestion?

    -- Workflow status
    -- 'draft'     — AI-generated, awaiting researcher review
    -- 'confirmed' — researcher confirmed (accepted or edited)
    -- 'deleted'   — soft-deleted by researcher
    status            text        NOT NULL DEFAULT 'draft'
                                  CHECK (status IN ('draft', 'confirmed', 'deleted')),

    confirmed_at      timestamptz,
    created_at        timestamptz NOT NULL DEFAULT now()
);

-- Index for the per-project, per-status queries the extension performs
CREATE INDEX IF NOT EXISTS entries_project_id_status_idx
    ON public.entries (project_id, status);

CREATE INDEX IF NOT EXISTS entries_created_at_idx
    ON public.entries (created_at ASC);


-- ============================================================
-- Six-role taxonomy reference (informational comment)
-- ============================================================
-- role_label must be one of:
--   'Scribe'       — AI polished human-specified content
--   'Executor'     — AI implemented a human-specified plan
--   'Evaluator-G'  — AI generated and assessed alternatives
--   'Evaluator-R'  — AI stress-tested a human position
--   'Co-ideator'   — AI introduced a concept the human adopted
--   'Promptee'     — AI shaped direction without human evaluation
--
-- Enforced by the application layer (config.js ROLE_LABELS).
-- Add a CHECK constraint here if stricter DB-level enforcement
-- is desired in future deployments.


-- ============================================================
-- Row Level Security (RLS)
-- Enable these after creating the tables. Each user can only
-- read and write their own data. The anon key is public in the
-- extension, so RLS is the primary access-control layer.
-- ============================================================

ALTER TABLE public.projects ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.entries  ENABLE ROW LEVEL SECURITY;

-- projects: authenticated user sees and modifies only their own rows
CREATE POLICY "Users manage own projects"
    ON public.projects
    FOR ALL
    TO authenticated
    USING       (auth.uid() = user_id)
    WITH CHECK  (auth.uid() = user_id);

-- entries: authenticated user sees and modifies entries for their own projects
CREATE POLICY "Users manage own entries"
    ON public.entries
    FOR ALL
    TO authenticated
    USING (
        project_id IN (
            SELECT id FROM public.projects WHERE user_id = auth.uid()
        )
    )
    WITH CHECK (
        project_id IN (
            SELECT id FROM public.projects WHERE user_id = auth.uid()
        )
    );
