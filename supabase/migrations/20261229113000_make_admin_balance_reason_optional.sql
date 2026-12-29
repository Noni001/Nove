CREATE OR REPLACE FUNCTION public.admin_set_virtual_wallet_balance(p_user_id uuid, p_account_type text, p_total_balance numeric, p_reason text DEFAULT NULL)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO ''
AS $function$
DECLARE
  v_admin uuid := auth.uid();
  v_available numeric;
  v_old_virtual numeric;
  v_new_virtual numeric;
  v_delta numeric;
  v_reason text := nullif(trim(coalesce(p_reason, '')), '');
BEGIN
  IF v_admin IS NULL OR NOT (SELECT private.is_admin()) THEN
    RAISE EXCEPTION 'Administrator access required';
  END IF;
  IF p_user_id IS NULL OR p_account_type NOT IN ('funding','trading') THEN
    RAISE EXCEPTION 'Invalid user or account';
  END IF;
  IF p_total_balance IS NULL OR p_total_balance < 0 THEN
    RAISE EXCEPTION 'Enter a non-negative balance';
  END IF;
  SELECT available_balance, virtual_credit INTO v_available, v_old_virtual
  FROM public.wallet_accounts
  WHERE user_id = p_user_id AND account_type = p_account_type
  FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Wallet account not found'; END IF;
  IF p_total_balance < v_available THEN
    RAISE EXCEPTION 'The target cannot be below verified available funds. Record a real payout or correction separately.';
  END IF;
  v_new_virtual := p_total_balance - v_available;
  v_delta := v_new_virtual - v_old_virtual;
  UPDATE public.wallet_accounts SET virtual_credit = v_new_virtual, updated_at = now()
  WHERE user_id = p_user_id AND account_type = p_account_type;
  IF v_delta <> 0 THEN
    INSERT INTO public.wallet_ledger(user_id, account_type, entry_type, amount, is_virtual, description, actor_id)
    VALUES (p_user_id, p_account_type, 'admin_balance_adjustment', v_delta, true, coalesce(v_reason, 'Admin balance adjustment'), v_admin);
  END IF;
  INSERT INTO public.audit_logs(actor_id, action, target_user_id, metadata)
  VALUES (v_admin, 'admin_set_display_balance', p_user_id,
    jsonb_build_object('account_type', p_account_type, 'previous_total', v_available + v_old_virtual,
      'new_total', p_total_balance, 'verified_available', v_available,
      'virtual_component', v_new_virtual, 'reason', v_reason));
END;
$function$;