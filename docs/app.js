(() => {
  const DEFAULT_API = 'https://healthify-calorie-backend.onrender.com';
  const state = {
    apiUrl: DEFAULT_API,
    secret: '',
    tab: 'overview',
    overview: null,
    legacyMode: false,
    users: [],
    foodsSource: 'base',
    foodsOffset: 0,
    foodsLimit: 40,
    foodsTotal: 0,
    workoutsOffset: 0,
    workoutsLimit: 40,
    workoutsTotal: 0,
    requests: [],
    activity: null,
    activeModalUserId: null,
  };

  const $ = (id) => document.getElementById(id);

  function esc(val) {
    return String(val ?? '')
      .replace(/&/g, '&amp;')
      .replace(/</g, '&lt;')
      .replace(/>/g, '&gt;')
      .replace(/"/g, '&quot;')
      .replace(/'/g, '&#39;');
  }

  function showBanner(msg, isError = false) {
    const el = $('banner-msg');
    if (!msg) {
      el.classList.add('hidden');
      return;
    }
    el.textContent = msg;
    el.className = `alert ${isError ? 'alert-err' : 'alert-info'}`;
  }

  async function api(path, options = {}) {
    const headers = {
      'Content-Type': 'application/json',
      'x-admin-secret': state.secret,
      ...(options.headers || {}),
    };
    const res = await fetch(`${state.apiUrl}${path}`, { ...options, headers });
    const text = await res.text();
    let data = null;
    try {
      data = text ? JSON.parse(text) : {};
    } catch (_) {
      data = null;
    }
    if (!res.ok) {
      const errMsg =
        (data && data.error) ||
        (data === null && text
          ? `Server returned HTTP ${res.status} (${
              res.status === 404 ? 'Endpoint not found on this backend deployment' : 'HTML/non-JSON response'
            })`
          : `HTTP ${res.status}`);
      const err = new Error(errMsg);
      err.status = res.status;
      throw err;
    }
    if (data === null) {
      throw new Error(`Unexpected non-JSON response (HTTP ${res.status}) from ${path}`);
    }
    return data;
  }

  async function fetchHealthSafe() {
    try {
      const res = await fetch(`${state.apiUrl}/health`);
      const text = await res.text();
      return text ? JSON.parse(text) : {};
    } catch (_) {
      return {};
    }
  }

  function saveSession(remember) {
    sessionStorage.setItem('hf_admin_api', state.apiUrl);
    sessionStorage.setItem('hf_admin_secret', state.secret);
    if (remember) {
      localStorage.setItem('hf_admin_api', state.apiUrl);
      localStorage.setItem('hf_admin_secret', state.secret);
    } else {
      localStorage.removeItem('hf_admin_secret');
    }
  }

  function clearSession() {
    sessionStorage.removeItem('hf_admin_secret');
    localStorage.removeItem('hf_admin_secret');
    state.secret = '';
  }

  async function loadLegacyOverview() {
    const [usersData, reqData, healthData] = await Promise.all([
      api('/api/v1/auth/admin/users'),
      api('/api/v1/auth/admin/food-requests'),
      fetchHealthSafe(),
    ]);
    const users = usersData.users || [];
    const requests = reqData.requests || [];
    const hc = healthData?.firestore?.hydrated_counts || {};
    state.users = users;
    state.requests = requests;

    const sumStat = (key) => users.reduce((acc, u) => acc + Number(u.stats?.[key] || 0), 0);

    return {
      legacy: true,
      storage: usersData.storage || {},
      counts: {
        users: users.length,
        onboarded_users: users.filter((u) => u.onboarding_completed).length,
        food_logs: hc.food_logs ?? sumStat('food_logs_count'),
        workout_logs: hc.workout_logs ?? sumStat('workout_logs_count'),
        water_logs: hc.water_logs ?? 0,
        weight_logs: hc.weight_logs ?? 0,
        steps_logs: hc.steps_logs ?? 0,
        sleep_logs: hc.sleep_logs ?? 0,
        custom_foods: hc.custom_foods ?? 0,
        global_cached_foods: hc.global_foods_cache ?? 0,
        saved_meals: hc.my_meals ?? 0,
        fasting_sessions: hc.fasting_sessions ?? 0,
        progress_photos: hc.progress_photos ?? sumStat('progress_photos_count'),
        food_requests_total: requests.length,
        food_requests_pending: requests.filter((r) => !r.status || r.status === 'pending').length,
        base_foods: 0,
        base_workouts: 0,
      },
      recent: {
        users: [...users].sort((a, b) => b.id - a.id).slice(0, 10),
        food_requests: requests.slice(0, 12),
        food_logs: [],
        workout_logs: [],
      },
    };
  }

  async function connectAndLoad() {
    let data;
    try {
      data = await api('/api/v1/auth/admin/overview');
      state.legacyMode = false;
    } catch (err) {
      if (err.status === 404) {
        data = await loadLegacyOverview();
        state.legacyMode = true;
      } else {
        throw err;
      }
    }
    state.overview = data;
    $('login-view').classList.add('hidden');
    $('app-view').classList.remove('hidden');
    $('sidebar-api').textContent = state.apiUrl;
    renderOverview();
    updateNavCounts();
    if (state.legacyMode && state.tab === 'overview') {
      showBanner(
        'Compatibility mode active: Render is running an earlier backend build. Users, User Inspector, Progress Photos, Food Requests & Firestore Sync work live. Redeploy backend (commit 901465b+) on Render for Foods DB, Workouts Catalog, Activity Feed, Delete User & Approve/Dismiss buttons.'
      );
    }
  }

  function updateNavCounts() {
    if (!state.overview) return;
    const c = state.overview.counts || {};
    $('nav-users-count').textContent = c.users ?? 0;
    $('nav-foods-count').textContent = (c.base_foods ?? 0) + (c.custom_foods ?? 0);
    $('nav-req-count').textContent = c.food_requests_pending ?? 0;
    $('nav-workouts-count').textContent = c.base_workouts ?? 0;

    const st = state.overview.storage || {};
    const fsEnabled = st.firestore?.enabled;
    const sb = $('storage-badge');
    sb.textContent = fsEnabled ? 'Firestore + SQLite' : 'SQLite';
    sb.className = `badge ${fsEnabled ? 'badge-green' : 'badge-orange'}`;
  }

  function renderOverview() {
    const o = state.overview;
    if (!o) return;
    const c = o.counts;
    const kpis = [
      ['Users', c.users, `${c.onboarded_users} onboarded`],
      ['Food Logs', c.food_logs, `${c.saved_meals} saved combos`],
      ['Workout Logs', c.workout_logs, `${c.fasting_sessions} fasting runs`],
      ['Base Foods', Number(c.base_foods || 0).toLocaleString(), 'Regional + Indian DB'],
      ['Global / Brand', c.global_cached_foods, 'Cached packaged items'],
      ['Custom Foods', c.custom_foods, 'User-created foods'],
      ['Food Requests', c.food_requests_pending, `${c.food_requests_total} total requests`],
      ['Progress Photos', c.progress_photos, `${c.weight_logs} weigh-ins`],
    ];
    $('kpi-grid').innerHTML = kpis
      .map(
        ([label, val, sub]) => `
        <div class="kpi-card">
          <div class="kpi-label">${esc(label)}</div>
          <div class="kpi-val">${esc(val)}</div>
          <div class="kpi-sub">${esc(sub)}</div>
        </div>`
      )
      .join('');

    $('overview-users').innerHTML = renderTable(
      ['ID', 'Name', 'Email / Phone', 'Budget', 'Goal'],
      (o.recent.users || []).map((u) => ({
        rowAttr: `class="clickable" data-user-id="${esc(u.id)}"`,
        cells: [
          `#${esc(u.id)}`,
          `<strong>${esc(u.name)}</strong>`,
          esc(u.email || u.phone || '-'),
          `${esc(u.daily_calorie_budget)} kcal`,
          `<span class="badge">${esc(u.goal_type)}</span>`,
        ],
      }))
    );

    $('overview-requests').innerHTML = renderTable(
      ['Food', 'Brand / Barcode', 'User', 'Status'],
      (o.recent.food_requests || []).map((r) => ({
        cells: [
          `<strong>${esc(r.food_name)}</strong>`,
          `${esc(r.brand || '-')} · <code>${esc(r.barcode || '-')}</code>`,
          esc(r.user_email || r.user_name || '-'),
          statusBadge(r.status),
        ],
      }))
    );

    $('overview-food-logs').innerHTML =
      state.legacyMode && !(o.recent.food_logs || []).length
        ? '<div style="padding:14px;color:var(--muted);font-size:13px">Global activity feed requires backend redeploy (commit 901465b+). Click any user row to inspect their recent food logs.</div>'
        : renderTable(
            ['Date', 'User', 'Food', 'Calories'],
            (o.recent.food_logs || []).map((f) => ({
              cells: [
                esc(f.diary_date),
                esc(f.user_name || `#${f.user_id}`),
                `${esc(f.food_name)} <span style="color:var(--muted)">(${esc(f.quantity)} ${esc(f.measure_name)})</span>`,
                `${Math.round(f.calories || 0)} kcal`,
              ],
            }))
          );

    $('overview-workout-logs').innerHTML =
      state.legacyMode && !(o.recent.workout_logs || []).length
        ? '<div style="padding:14px;color:var(--muted);font-size:13px">Global workout feed requires backend redeploy (commit 901465b+). Click any user row to inspect their workout logs.</div>'
        : renderTable(
            ['Date', 'User', 'Workout', 'Burned'],
            (o.recent.workout_logs || []).map((w) => ({
              cells: [
                esc(w.diary_date),
                esc(w.user_name || `#${w.user_id}`),
                `${esc(w.workout_name)} <span style="color:var(--muted)">(${Math.round(w.duration_mins || 0)}m)</span>`,
                `-${Math.round(w.calories_burned || 0)} kcal`,
              ],
            }))
          );
  }

  function statusBadge(s) {
    const v = String(s || 'pending').toLowerCase();
    const cls = v === 'added' ? 'badge-green' : v === 'dismissed' ? 'badge-red' : 'badge-orange';
    return `<span class="badge ${cls}">${esc(v)}</span>`;
  }

  function renderTable(headers, rows) {
    if (!rows.length) {
      return '<div style="padding:14px;color:var(--muted);font-size:13px">No records found.</div>';
    }
    return `
      <table>
        <thead><tr>${headers.map((h) => `<th>${esc(h)}</th>`).join('')}</tr></thead>
        <tbody>
          ${rows
            .map(
              (r) =>
                `<tr ${r.rowAttr || ''}>${r.cells.map((c) => `<td>${c}</td>`).join('')}</tr>`
            )
            .join('')}
        </tbody>
      </table>`;
  }

  async function loadUsers() {
    const data = await api('/api/v1/auth/admin/users');
    state.users = data.users || [];
    renderUsers();
  }

  function renderUsers() {
    const q = $('user-search').value.trim().toLowerCase();
    const sort = $('user-sort').value;
    let list = state.users.filter((u) => {
      if (!q) return true;
      return `${u.name} ${u.email || ''} ${u.phone || ''} ${u.goal_type || ''}`.toLowerCase().includes(q);
    });
    if (sort === 'newest') list = [...list].sort((a, b) => b.id - a.id);
    else if (sort === 'logs') {
      list = [...list].sort(
        (a, b) => (b.stats?.food_logs_count || 0) - (a.stats?.food_logs_count || 0)
      );
    } else {
      list = [...list].sort((a, b) => a.id - b.id);
    }

    $('users-table').innerHTML = renderTable(
      ['ID', 'User', 'Goal / Body', 'Daily Budget', 'Activity Stats', 'Joined', 'Actions'],
      list.map((u) => {
        const st = u.stats || {};
        return {
          rowAttr: `class="clickable" data-user-id="${esc(u.id)}"`,
          cells: [
            `#${esc(u.id)}`,
            `<strong>${esc(u.name)}</strong><br><span style="color:var(--muted);font-size:12px">${esc(u.email || u.phone || '-')}</span>`,
            `<span class="badge">${esc(u.goal_type)}</span><br><span style="color:var(--muted);font-size:12px">${esc(u.weight_kg)}kg → ${esc(u.target_weight_kg)}kg</span>`,
            `<strong>${esc(u.daily_calorie_budget)} kcal</strong><br><span style="color:var(--muted);font-size:11.5px">P ${Math.round(u.protein_budget_g)}g · C ${Math.round(u.carbs_budget_g)}g · F ${Math.round(u.fats_budget_g)}g</span>`,
            `<span style="font-size:12px">Food: ${st.food_logs_count || 0} · Workouts: ${st.workout_logs_count || 0}<br>Photos: ${st.progress_photos_count || 0} · Water: ${st.water_days_count || 0}d</span>`,
            `<span style="font-size:12px;color:var(--muted)">${esc((u.created_at || '').slice(0, 10))}</span>`,
            `<button class="btn btn-sm" data-inspect-user="${esc(u.id)}">Inspect</button>`,
          ],
        };
      })
    );
  }

  async function openUserModal(userId) {
    state.activeModalUserId = userId;
    $('user-modal').classList.remove('hidden');
    $('modal-user-name').textContent = `Loading user #${userId}...`;
    $('modal-user-sub').textContent = '';
    $('modal-body').innerHTML = '<p style="color:var(--muted)">Loading user details & progress photos...</p>';

    try {
      const data = await api(`/api/v1/auth/admin/users/${userId}?include_images=true`);
      const u = data.user;
      const r = data.recent || {};
      $('modal-user-name').textContent = `${u.name} (#${u.id})`;
      $('modal-user-sub').textContent = `${u.email || u.phone || 'No email/phone'} · Created ${(u.created_at || '').slice(0, 19).replace('T', ' ')}`;

      const photosHtml = (r.progress_photos || []).length
        ? `<div class="photo-grid">${r.progress_photos
            .map(
              (p) => `
              <div class="photo-card">
                <img src="data:image/jpeg;base64,${esc(p.image_base64 || '')}" alt="Progress photo">
                <div style="font-size:12px;font-weight:700;margin-top:6px">${esc(p.diary_date)} ${p.weight_kg ? `· ${esc(p.weight_kg)}kg` : ''}</div>
                <div style="font-size:11px;color:var(--muted)">${esc(p.note || '')}</div>
              </div>`
            )
            .join('')}</div>`
        : '<div style="color:var(--muted);font-size:13px">No progress photos saved.</div>';

      $('modal-body').innerHTML = `
        <div class="kpi-grid" style="margin-top:12px">
          <div class="kpi-card"><div class="kpi-label">Calorie Budget</div><div class="kpi-val">${esc(u.daily_calorie_budget)}</div><div class="kpi-sub">BMR ${Math.round(u.bmr)} · TDEE ${Math.round(u.tdee)}</div></div>
          <div class="kpi-card"><div class="kpi-label">Body</div><div class="kpi-val">${esc(u.weight_kg)} kg</div><div class="kpi-sub">Target ${esc(u.target_weight_kg)} kg · ${esc(u.height_cm)} cm</div></div>
          <div class="kpi-card"><div class="kpi-label">Goals</div><div class="kpi-val">${esc(u.steps_goal)}</div><div class="kpi-sub">Steps · ${esc(u.water_goal_ml)} ml · ${esc(u.sleep_goal_hours)}h</div></div>
        </div>
        <div class="card">
          <h4 class="card-title" style="margin-bottom:8px">Recent Food Logs</h4>
          ${renderTable(
            ['Date', 'Meal', 'Food', 'Qty', 'Calories'],
            (r.food_logs || []).map((f) => ({
              cells: [esc(f.diary_date), esc(f.meal_type), esc(f.food_name), `${esc(f.quantity)} ${esc(f.measure_name)}`, `${Math.round(f.calories)} kcal`],
            }))
          )}
        </div>
        <div class="card">
          <h4 class="card-title" style="margin-bottom:8px">Recent Workouts</h4>
          ${renderTable(
            ['Date', 'Workout', 'Duration', 'Burned'],
            (r.workout_logs || []).map((w) => ({
              cells: [esc(w.diary_date), esc(w.workout_name), `${Math.round(w.duration_mins)} min`, `-${Math.round(w.calories_burned)} kcal`],
            }))
          )}
        </div>
        <div class="card">
          <h4 class="card-title" style="margin-bottom:8px">Progress Photos (${(r.progress_photos || []).length})</h4>
          ${photosHtml}
        </div>
      `;
    } catch (err) {
      $('modal-body').innerHTML = `<div class="alert alert-err">${esc(err.message)}</div>`;
    }
  }

  function renderRedeployNotice(targetId, featureName) {
    $(targetId).innerHTML = `
      <div class="alert alert-info" style="margin:0">
        <strong>Backend update needed for ${esc(featureName)}:</strong>
        Redeploy backend on Render (commit <code>901465b+</code>) to enable ${esc(featureName)} explorer.
      </div>`;
  }

  async function loadFoods() {
    const q = encodeURIComponent($('food-search').value.trim());
    const cat = encodeURIComponent($('food-cat').value);
    let data;
    try {
      data = await api(
        `/api/v1/auth/admin/foods?source=${state.foodsSource}&q=${q}&category=${cat}&limit=${state.foodsLimit}&offset=${state.foodsOffset}`
      );
    } catch (err) {
      if (err.status === 404) {
        renderRedeployNotice('foods-table', 'Foods Database');
        $('foods-page-info').textContent = 'Unavailable until Render redeploys commit 901465b+';
        $('foods-prev').disabled = true;
        $('foods-next').disabled = true;
        return;
      }
      throw err;
    }
    state.foodsTotal = data.total || 0;
    const sum = data.summary || {};
    $('src-base-cnt').textContent = Number(sum.base_count || 0).toLocaleString();
    $('src-global-cnt').textContent = sum.global_count ?? 0;
    $('src-custom-cnt').textContent = sum.custom_count ?? 0;

    $('foods-table').innerHTML = renderTable(
      ['ID', 'Food Name', 'Category', 'Per 100g Macros', 'Default Serve', 'Extra'],
      (data.items || []).map((f) => ({
        cells: [
          `#${esc(f.food_id || f.fdc_id || f.id)}`,
          `<strong>${esc(f.food_name)}</strong>`,
          `<span class="badge">${esc(f.food_category || '-')}</span>`,
          `<strong>${Math.round(f.calories || 0)} kcal</strong> · P ${Number(f.protein || 0).toFixed(1)}g · C ${Number(f.carbs || 0).toFixed(1)}g · F ${Number(f.fats || 0).toFixed(1)}g`,
          `${esc(f.measure_name || 'serve')} (${Math.round(f.measure_weight || 100)}g)`,
          f.owner_email
            ? esc(f.owner_email)
            : f.barcode
            ? `<code>${esc(f.barcode)}</code>`
            : `<span style="color:var(--muted)">Rank ${esc(f.food_rank ?? '-')}</span>`,
        ],
      }))
    );

    const start = state.foodsTotal === 0 ? 0 : state.foodsOffset + 1;
    const end = Math.min(state.foodsOffset + state.foodsLimit, state.foodsTotal);
    $('foods-page-info').textContent = `Showing ${start}–${end} of ${state.foodsTotal.toLocaleString()} items`;
    $('foods-prev').disabled = state.foodsOffset <= 0;
    $('foods-next').disabled = end >= state.foodsTotal;
  }

  async function loadRequests() {
    const data = await api('/api/v1/auth/admin/food-requests');
    state.requests = data.requests || [];
    renderRequests();
  }

  function renderRequests() {
    const q = $('req-search').value.trim().toLowerCase();
    const stFilter = $('req-status-filter').value;
    const list = state.requests.filter((r) => {
      if (stFilter && r.status !== stFilter) return false;
      if (!q) return true;
      return `${r.food_name} ${r.brand || ''} ${r.barcode || ''} ${r.user_email || ''}`.toLowerCase().includes(q);
    });

    $('requests-table').innerHTML = renderTable(
      ['ID', 'Requested Food', 'Barcode / Pack', 'User', 'Notes', 'Status', 'Actions'],
      list.map((r) => ({
        cells: [
          `#${esc(r.id)}`,
          `<strong>${esc(r.food_name)}</strong><br><span style="color:var(--muted);font-size:12px">${esc(r.brand || '-')}</span>`,
          `<code>${esc(r.barcode || '-')}</code><br><span style="color:var(--muted);font-size:12px">${esc(r.pack_size || '-')}</span>`,
          `${esc(r.user_name || '-')}<br><span style="color:var(--muted);font-size:12px">${esc(r.user_email || '')}</span>`,
          `<span style="font-size:12px;color:var(--muted)">${esc(r.notes || '-')}</span>`,
          statusBadge(r.status),
          `<div style="display:flex;gap:6px;flex-wrap:wrap">
            <button class="btn btn-sm" data-req-id="${esc(r.id)}" data-req-status="added">Mark Added</button>
            <button class="btn btn-sm btn-danger" data-req-id="${esc(r.id)}" data-req-status="dismissed">Dismiss</button>
          </div>`,
        ],
      }))
    );
  }

  async function loadWorkouts() {
    const q = encodeURIComponent($('workout-search').value.trim());
    const cat = encodeURIComponent($('workout-cat').value);
    let data;
    try {
      data = await api(
        `/api/v1/auth/admin/workouts?q=${q}&category=${cat}&limit=${state.workoutsLimit}&offset=${state.workoutsOffset}`
      );
    } catch (err) {
      if (err.status === 404) {
        renderRedeployNotice('workouts-table', 'Workouts Catalog');
        $('workouts-page-info').textContent = 'Unavailable until Render redeploys commit 901465b+';
        $('workouts-prev').disabled = true;
        $('workouts-next').disabled = true;
        return;
      }
      throw err;
    }
    state.workoutsTotal = data.total || 0;
    $('workouts-table').innerHTML = renderTable(
      ['ID', 'Exercise', 'Category', 'Group', 'Level', 'MET'],
      (data.items || []).map((w) => ({
        cells: [
          `#${esc(w.id)}`,
          `<strong>${esc(w.name)}</strong>`,
          `<span class="badge">${esc(w.category || '-')}</span>`,
          esc(w.activity_group || '-'),
          esc(w.level || '-'),
          `<strong>${Number(w.met || 0).toFixed(1)} MET</strong>`,
        ],
      }))
    );
    const start = state.workoutsTotal === 0 ? 0 : state.workoutsOffset + 1;
    const end = Math.min(state.workoutsOffset + state.workoutsLimit, state.workoutsTotal);
    $('workouts-page-info').textContent = `Showing ${start}–${end} of ${state.workoutsTotal.toLocaleString()} workouts`;
    $('workouts-prev').disabled = state.workoutsOffset <= 0;
    $('workouts-next').disabled = end >= state.workoutsTotal;
  }

  async function loadActivity(includeImages = false) {
    let data;
    try {
      data = await api(`/api/v1/auth/admin/activity?limit=35${includeImages ? '&include_images=true' : ''}`);
    } catch (err) {
      if (err.status === 404) {
        renderRedeployNotice('activity-photos', 'Activity & Photos Feed');
        ['activity-meals', 'activity-fasting', 'activity-foods', 'activity-workouts'].forEach((id) => {
          $(id).innerHTML = '<div style="padding:12px;color:var(--muted);font-size:13px">Requires backend redeploy (commit 901465b+). Click any user in Users tab to view their individual logs and photos.</div>';
        });
        return;
      }
      throw err;
    }
    state.activity = data;

    const photos = data.progress_photos || [];
    $('activity-photos').innerHTML = photos.length
      ? includeImages
        ? `<div class="photo-grid">${photos
            .map(
              (p) => `
              <div class="photo-card">
                <img src="data:image/jpeg;base64,${esc(p.image_base64 || '')}" alt="Photo">
                <div style="font-size:12px;font-weight:700;margin-top:6px">${esc(p.user_name || `#${p.user_id}`)}</div>
                <div style="font-size:11px;color:var(--muted)">${esc(p.diary_date)} ${p.weight_kg ? `· ${esc(p.weight_kg)}kg` : ''}</div>
              </div>`
            )
            .join('')}</div>`
        : `<p style="font-size:13px;color:var(--muted);margin:0">${photos.length} progress photos recorded. Click <strong>Load Photo Thumbnails</strong> to fetch image previews.</p>`
      : '<p style="font-size:13px;color:var(--muted);margin:0">No progress photos saved yet.</p>';

    $('activity-meals').innerHTML = renderTable(
      ['Name', 'User', 'Slot', 'Calories'],
      (data.saved_meals || []).map((m) => ({
        cells: [`<strong>${esc(m.name)}</strong>`, esc(m.user_name || `#${m.user_id}`), esc(m.meal_type), `${Math.round(m.total_calories || 0)} kcal`],
      }))
    );

    $('activity-fasting').innerHTML = renderTable(
      ['User', 'Plan', 'Started', 'State'],
      (data.fasting_sessions || []).map((f) => ({
        cells: [
          esc(f.user_name || `#${f.user_id}`),
          `${esc(f.plan_name)} (${esc(f.fasting_hours)}h)`,
          esc((f.started_at || '').slice(0, 16).replace('T', ' ')),
          f.is_active ? '<span class="badge badge-orange">Active</span>' : '<span class="badge badge-green">Ended</span>',
        ],
      }))
    );

    $('activity-foods').innerHTML = renderTable(
      ['Date', 'User', 'Food', 'Macros'],
      (data.food_logs || []).map((f) => ({
        cells: [
          esc(f.diary_date),
          esc(f.user_name || `#${f.user_id}`),
          `<strong>${esc(f.food_name)}</strong> (${esc(f.meal_type)})`,
          `${Math.round(f.calories || 0)} kcal · P ${Number(f.protein || 0).toFixed(1)}g`,
        ],
      }))
    );

    $('activity-workouts').innerHTML = renderTable(
      ['Date', 'User', 'Workout', 'Burned'],
      (data.workout_logs || []).map((w) => ({
        cells: [
          esc(w.diary_date),
          esc(w.user_name || `#${w.user_id}`),
          `<strong>${esc(w.workout_name)}</strong> (${Math.round(w.duration_mins || 0)}m)`,
          `-${Math.round(w.calories_burned || 0)} kcal`,
        ],
      }))
    );
  }

  async function loadSystem() {
    const health = await fetchHealthSafe();
    $('system-json').textContent = JSON.stringify({ health, admin_storage: state.overview?.storage, legacy_mode: state.legacyMode }, null, 2);
    $('legal-links').innerHTML = `
      <div><strong>Privacy Policy URL:</strong> <a href="${esc(state.apiUrl)}/privacy" target="_blank" rel="noopener">${esc(state.apiUrl)}/privacy</a></div>
      <div><strong>Account Deletion URL:</strong> <a href="${esc(state.apiUrl)}/account-deletion" target="_blank" rel="noopener">${esc(state.apiUrl)}/account-deletion</a></div>
      <div><strong>Health Check URL:</strong> <a href="${esc(state.apiUrl)}/health" target="_blank" rel="noopener">${esc(state.apiUrl)}/health</a></div>
    `;
  }

  const TAB_TITLES = {
    overview: ['Overview', 'Live platform metrics & recent activity'],
    users: ['Users', 'Search accounts, inspect logs & progress photos'],
    foods: ['Foods Database', 'Browse base 16,810 foods, brand cache & user custom foods'],
    requests: ['Food Requests', 'Manage user-submitted packaged food & catalog requests'],
    workouts: ['Workouts Catalog', 'Browse 2,292+ exercises & MET values'],
    activity: ['Activity & Photos', 'Cross-user meals, fasting, workouts & progress photos'],
    system: ['System & Legal', 'Backend diagnostics, Firestore status & Play Store URLs'],
  };

  async function switchTab(tab) {
    state.tab = tab;
    document.querySelectorAll('.nav-btn').forEach((b) => b.classList.toggle('active', b.dataset.tab === tab));
    document.querySelectorAll('.tab-panel').forEach((p) => p.classList.toggle('hidden', p.id !== `tab-${tab}`));
    const [t, sub] = TAB_TITLES[tab] || ['Admin', ''];
    $('page-title').textContent = t;
    $('page-sub').textContent = sub;
    showBanner('');
    try {
      if (tab === 'overview') await connectAndLoad();
      if (tab === 'users') await loadUsers();
      if (tab === 'foods') await loadFoods();
      if (tab === 'requests') await loadRequests();
      if (tab === 'workouts') await loadWorkouts();
      if (tab === 'activity') await loadActivity(false);
      if (tab === 'system') await loadSystem();
    } catch (err) {
      showBanner(err.message, true);
    }
  }

  // Event wiring
  $('preset-prod').addEventListener('click', () => { $('api-url').value = DEFAULT_API; });
  $('preset-local').addEventListener('click', () => { $('api-url').value = 'http://localhost:4000'; });

  $('login-form').addEventListener('submit', async (e) => {
    e.preventDefault();
    const msgEl = $('login-msg');
    msgEl.classList.add('hidden');
    const btn = $('login-btn');
    btn.disabled = true;
    btn.textContent = 'Connecting...';
    state.apiUrl = $('api-url').value.trim().replace(/\/+$/, '');
    state.secret = $('admin-secret').value.trim();
    try {
      await connectAndLoad();
      saveSession($('remember-secret').checked);
    } catch (err) {
      msgEl.textContent = err.message;
      msgEl.classList.remove('hidden');
    } finally {
      btn.disabled = false;
      btn.textContent = 'Connect to Admin Console';
    }
  });

  $('logout-btn').addEventListener('click', () => {
    clearSession();
    $('app-view').classList.add('hidden');
    $('login-view').classList.remove('hidden');
  });

  document.querySelectorAll('.nav-btn').forEach((b) => {
    b.addEventListener('click', () => switchTab(b.dataset.tab));
  });

  $('refresh-btn').addEventListener('click', () => switchTab(state.tab));
  $('sync-fs-btn').addEventListener('click', async () => {
    try {
      showBanner('Backfilling SQLite records to Firestore...');
      const res = await api('/api/v1/auth/admin/sync-firestore', { method: 'POST' });
      showBanner(`Firestore backfill complete: ${JSON.stringify(res.uploaded)}`);
      await connectAndLoad();
    } catch (err) {
      showBanner(err.message, true);
    }
  });

  $('user-search').addEventListener('input', renderUsers);
  $('user-sort').addEventListener('change', renderUsers);

  document.addEventListener('click', (e) => {
    const inspectBtn = e.target.closest('[data-inspect-user]');
    if (inspectBtn) {
      openUserModal(Number(inspectBtn.dataset.inspectUser));
      return;
    }
    const userRow = e.target.closest('tr[data-user-id]');
    if (userRow) {
      openUserModal(Number(userRow.dataset.userId));
      return;
    }
    const reqBtn = e.target.closest('[data-req-id]');
    if (reqBtn) {
      const id = Number(reqBtn.dataset.reqId);
      const status = reqBtn.dataset.reqStatus;
      api(`/api/v1/auth/admin/food-requests/${id}`, {
        method: 'PATCH',
        body: JSON.stringify({ status }),
      })
        .then(() => {
          showBanner(`Marked request #${id} as ${status}`);
          return loadRequests();
        })
        .catch((err) => showBanner(err.message, true));
    }
  });

  $('modal-close').addEventListener('click', () => $('user-modal').classList.add('hidden'));
  $('user-modal').addEventListener('click', (e) => {
    if (e.target.id === 'user-modal') $('user-modal').classList.add('hidden');
  });
  $('modal-delete-user').addEventListener('click', async () => {
    const id = state.activeModalUserId;
    if (!id) return;
    if (!window.confirm(`Permanently delete user #${id} and ALL their logs, photos, and tokens?`)) return;
    try {
      await api(`/api/v1/auth/admin/users/${id}`, { method: 'DELETE' });
      $('user-modal').classList.add('hidden');
      showBanner(`Deleted user #${id}`);
      await connectAndLoad();
      if (state.tab === 'users') await loadUsers();
    } catch (err) {
      showBanner(err.message, true);
    }
  });

  document.querySelectorAll('.food-src-btn').forEach((btn) => {
    btn.addEventListener('click', () => {
      state.foodsSource = btn.dataset.src;
      state.foodsOffset = 0;
      document.querySelectorAll('.food-src-btn').forEach((b) =>
        b.classList.toggle('btn-primary', b.dataset.src === state.foodsSource)
      );
      loadFoods().catch((err) => showBanner(err.message, true));
    });
  });
  $('food-search-btn').addEventListener('click', () => {
    state.foodsOffset = 0;
    loadFoods().catch((err) => showBanner(err.message, true));
  });
  $('food-search').addEventListener('keydown', (e) => {
    if (e.key === 'Enter') {
      state.foodsOffset = 0;
      loadFoods().catch((err) => showBanner(err.message, true));
    }
  });
  $('food-cat').addEventListener('change', () => {
    state.foodsOffset = 0;
    loadFoods().catch((err) => showBanner(err.message, true));
  });
  $('foods-prev').addEventListener('click', () => {
    state.foodsOffset = Math.max(0, state.foodsOffset - state.foodsLimit);
    loadFoods().catch((err) => showBanner(err.message, true));
  });
  $('foods-next').addEventListener('click', () => {
    state.foodsOffset += state.foodsLimit;
    loadFoods().catch((err) => showBanner(err.message, true));
  });

  $('req-search').addEventListener('input', renderRequests);
  $('req-status-filter').addEventListener('change', renderRequests);

  $('workout-search-btn').addEventListener('click', () => {
    state.workoutsOffset = 0;
    loadWorkouts().catch((err) => showBanner(err.message, true));
  });
  $('workout-search').addEventListener('keydown', (e) => {
    if (e.key === 'Enter') {
      state.workoutsOffset = 0;
      loadWorkouts().catch((err) => showBanner(err.message, true));
    }
  });
  $('workout-cat').addEventListener('change', () => {
    state.workoutsOffset = 0;
    loadWorkouts().catch((err) => showBanner(err.message, true));
  });
  $('workouts-prev').addEventListener('click', () => {
    state.workoutsOffset = Math.max(0, state.workoutsOffset - state.workoutsLimit);
    loadWorkouts().catch((err) => showBanner(err.message, true));
  });
  $('workouts-next').addEventListener('click', () => {
    state.workoutsOffset += state.workoutsLimit;
    loadWorkouts().catch((err) => showBanner(err.message, true));
  });

  $('load-photos-btn').addEventListener('click', () => {
    loadActivity(true).catch((err) => showBanner(err.message, true));
  });

  // Restore saved session if present
  const savedApi = sessionStorage.getItem('hf_admin_api') || localStorage.getItem('hf_admin_api');
  const savedSecret = sessionStorage.getItem('hf_admin_secret') || localStorage.getItem('hf_admin_secret');
  if (savedApi) $('api-url').value = savedApi;
  if (savedSecret) {
    state.apiUrl = (savedApi || DEFAULT_API).replace(/\/+$/, '');
    state.secret = savedSecret;
    $('admin-secret').value = savedSecret;
    $('remember-secret').checked = Boolean(localStorage.getItem('hf_admin_secret'));
    connectAndLoad().catch(() => {});
  }
})();
