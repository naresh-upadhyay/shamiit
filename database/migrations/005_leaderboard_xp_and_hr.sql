-- 005: Company & Partner Team Leaderboard XP System + Internal Company HR Operations
CREATE TABLE IF NOT EXISTS public.leaderboard_levels (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    level_number INT NOT NULL UNIQUE,
    name TEXT NOT NULL,
    min_xp INT NOT NULL,
    badge_emoji TEXT NOT NULL DEFAULT '⭐',
    color_hex TEXT NOT NULL DEFAULT '#10B981',
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS public.leaderboard_badges (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    code TEXT NOT NULL UNIQUE,
    title TEXT NOT NULL,
    description TEXT NOT NULL DEFAULT '',
    icon_emoji TEXT NOT NULL DEFAULT '🏆',
    category TEXT NOT NULL DEFAULT 'partner_success',
    xp_reward INT NOT NULL DEFAULT 100,
    is_active BOOLEAN NOT NULL DEFAULT TRUE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS public.team_xp_profiles (
    user_id UUID PRIMARY KEY REFERENCES public.master_users(id) ON DELETE CASCADE,
    total_xp INT NOT NULL DEFAULT 0,
    current_level INT NOT NULL DEFAULT 1,
    streak_days INT NOT NULL DEFAULT 0,
    badges_earned INT NOT NULL DEFAULT 0,
    monthly_xp INT NOT NULL DEFAULT 0,
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS public.leaderboard_xp_events (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    user_id UUID NOT NULL REFERENCES public.master_users(id) ON DELETE CASCADE,
    awarded_by UUID REFERENCES public.master_users(id) ON DELETE SET NULL,
    category TEXT NOT NULL DEFAULT 'milestone',
    title TEXT NOT NULL,
    xp_delta INT NOT NULL,
    reference_type TEXT,
    reference_id TEXT,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS public.hr_employees (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    user_id UUID UNIQUE REFERENCES public.master_users(id) ON DELETE SET NULL,
    employee_code TEXT NOT NULL UNIQUE,
    full_name TEXT NOT NULL,
    email TEXT NOT NULL UNIQUE,
    department TEXT NOT NULL DEFAULT 'Partner Success',
    designation TEXT NOT NULL DEFAULT 'Partner Success Manager',
    employment_type TEXT NOT NULL DEFAULT 'full_time' CHECK (employment_type IN ('full_time', 'contract', 'intern')),
    status TEXT NOT NULL DEFAULT 'active' CHECK (status IN ('active', 'on_leave', 'notice_period', 'exited')),
    monthly_salary NUMERIC(12, 2) NOT NULL DEFAULT 0,
    joined_on DATE NOT NULL DEFAULT CURRENT_DATE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS public.hr_recruitment_jobs (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    title TEXT NOT NULL,
    department TEXT NOT NULL,
    location TEXT NOT NULL DEFAULT 'Remote / Hybrid',
    employment_type TEXT NOT NULL DEFAULT 'Full Time',
    openings INT NOT NULL DEFAULT 1,
    status TEXT NOT NULL DEFAULT 'open' CHECK (status IN ('draft', 'open', 'paused', 'closed')),
    description TEXT NOT NULL DEFAULT '',
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS public.hr_policies (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    title TEXT NOT NULL,
    category TEXT NOT NULL DEFAULT 'Security & Compliance',
    version TEXT NOT NULL DEFAULT '1.0',
    summary TEXT NOT NULL DEFAULT '',
    is_mandatory BOOLEAN NOT NULL DEFAULT TRUE,
    effective_date DATE NOT NULL DEFAULT CURRENT_DATE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- Helper stored procedure to award Team XP & automatically recalculate level
CREATE OR REPLACE FUNCTION public.sp_award_team_xp(
    p_user_id UUID,
    p_awarded_by UUID,
    p_category TEXT,
    p_title TEXT,
    p_xp_delta INT,
    p_ref_type TEXT DEFAULT NULL,
    p_ref_id TEXT DEFAULT NULL
) RETURNS TABLE(new_total_xp INT, new_level INT) AS $$
DECLARE
    v_total INT;
    v_lvl INT;
BEGIN
    INSERT INTO public.leaderboard_xp_events (user_id, awarded_by, category, title, xp_delta, reference_type, reference_id)
    VALUES (p_user_id, p_awarded_by, COALESCE(NULLIF(p_category, ''), 'milestone'), p_title, p_xp_delta, p_ref_type, p_ref_id);

    INSERT INTO public.team_xp_profiles (user_id, total_xp, monthly_xp)
    VALUES (p_user_id, GREATEST(0, p_xp_delta), GREATEST(0, p_xp_delta))
    ON CONFLICT (user_id) DO UPDATE SET
        total_xp = GREATEST(0, public.team_xp_profiles.total_xp + p_xp_delta),
        monthly_xp = GREATEST(0, public.team_xp_profiles.monthly_xp + p_xp_delta),
        updated_at = NOW();

    SELECT total_xp INTO v_total FROM public.team_xp_profiles WHERE user_id = p_user_id;

    SELECT COALESCE(MAX(level_number), 1) INTO v_lvl
    FROM public.leaderboard_levels
    WHERE min_xp <= v_total;

    UPDATE public.team_xp_profiles SET current_level = v_lvl WHERE user_id = p_user_id;

    RETURN QUERY SELECT v_total, v_lvl;
END;
$$ LANGUAGE plpgsql;
