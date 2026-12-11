/* Pure ASCII WebUI SPA controller for open77_civjobs. */
(function () {
  "use strict";

  var bridge = window.Open77 || {
    on: function () {},
    emit: function () {},
    ready: function () {}
  };

  var appState = {
    panel: null,
    playerState: null,
    catalogPage: { items: [], page: 1, totalPages: 1, total: 0 },
    cart: {},
    hudTimerId: null
  };

  function el(id) {
    return document.getElementById(id);
  }

  function emitEvent(type, payload) {
    var msg = Object.assign({ type: type }, payload || {});
    bridge.emit("civjobs:event", msg);
  }

  function fmtMoney(n) {
    return "$" + Math.round(Number(n) || 0).toLocaleString("en-US");
  }

  function fmtDuration(sec) {
    var s = Math.max(0, Math.floor(sec));
    var m = Math.floor(s / 60);
    var r = s % 60;
    return (m < 10 ? "0" : "") + m + ":" + (r < 10 ? "0" : "") + r;
  }

  function openModal(panel) {
    appState.panel = panel;
    el("agency-modal").classList.toggle("hidden", panel !== "agency");
    el("merchant-modal").classList.toggle("hidden", panel !== "merchant");
    if (panel === "merchant") {
      requestCatalogPage(1);
    }
  }

  function closeModals() {
    appState.panel = null;
    el("agency-modal").classList.add("hidden");
    el("merchant-modal").classList.add("hidden");
    emitEvent("close");
  }

  function renderMiniHud(st) {
    var hud = el("mini-hud");
    if (!st || !st.shift || st.shift.status !== "active") {
      hud.classList.add("hidden");
      return;
    }
    hud.classList.remove("hidden");
    var jobCfg = (st.jobs || []).find(function (j) { return j.id === st.shift.job_id; });
    el("hud-job-name").textContent = jobCfg ? jobCfg.label : st.shift.job_id;
    var totalEarn = (st.shift.paycheck_earned || 0) + (st.shift.task_earned || 0) + (st.shift.tips_earned || 0);
    el("hud-earnings").textContent = fmtMoney(totalEarn);
    el("hud-tent").textContent = st.activeTent ? st.activeTent.shop_name : "Not Deployed";
    el("hud-npc").textContent = st.activeNpcClient ? st.activeNpcClient.summary : "Waiting / Open";
  }

  function renderAgency(st) {
    if (!st) return;
    el("agency-cash").textContent = fmtMoney(st.balance && st.balance.cash);
    el("agency-backend").textContent = st.backend || "kvp";

    var banner = el("agency-shift-banner");
    var npcBanner = el("npc-client-banner");
    var btnReqNpc = el("btn-request-npc");
    var btnServeNpc = el("btn-serve-npc");
    var btnDismissNpc = el("btn-dismiss-npc");
    if (st.shift && st.shift.status === "active") {
      banner.classList.remove("hidden");
      var activeJob = (st.jobs || []).find(function (j) { return j.id === st.shift.job_id; });
      el("banner-job-label").textContent = activeJob ? activeJob.label : st.shift.job_id;
      el("banner-epoch").textContent = "Epoch #" + String(st.workEpoch || 1);
      if (st.activeNpcClient) {
        npcBanner.textContent = "Active NPC Client: " + String(st.activeNpcClient.summary || "");
        npcBanner.classList.remove("hidden");
        btnReqNpc.classList.add("hidden");
        btnServeNpc.classList.remove("hidden");
        btnDismissNpc.classList.remove("hidden");
      } else {
        npcBanner.classList.add("hidden");
        btnReqNpc.classList.remove("hidden");
        btnServeNpc.classList.add("hidden");
        btnDismissNpc.classList.add("hidden");
      }
    } else {
      banner.classList.add("hidden");
      npcBanner.classList.add("hidden");
    }

    var grid = el("jobs-grid");
    grid.innerHTML = "";
    (st.jobs || []).forEach(function (job) {
      var isActive = st.shift && st.shift.job_id === job.id;
      var card = document.createElement("div");
      card.className = "job-card" + (isActive ? " active" : "");

      var top = document.createElement("div");
      top.className = "job-card-top";
      var left = document.createElement("div");
      var cat = document.createElement("div");
      cat.className = "job-category";
      cat.textContent = job.category;
      var title = document.createElement("div");
      title.className = "job-title";
      title.textContent = job.label;
      left.appendChild(cat);
      left.appendChild(title);

      var STAR = String.fromCharCode(0x2605);
      var repBadge = document.createElement("span");
      repBadge.className = "badge badge-ok";
      repBadge.textContent = Number(job.ratingAvg || 5.0).toFixed(2) + STAR + " " + String(job.reputationBadge || "New");
      top.appendChild(left);
      top.appendChild(repBadge);

      var desc = document.createElement("div");
      desc.className = "job-desc";
      desc.textContent = job.description;

      var stats = document.createElement("div");
      stats.className = "job-stats";
      stats.textContent = "Paycheck: " + fmtMoney(job.paycheckBase) +
        " | Jobs: " + String(job.completedJobs || 0) +
        " | Reliability: " + String(job.reliabilityPct != null ? job.reliabilityPct : 100) + "%";

      var btn = document.createElement("button");
      if (!job.eligible) {
        btn.className = "btn btn-secondary";
        btn.disabled = true;
        btn.textContent = "Disabled (" + String(job.ineligibleReason || "conflict") + ")";
      } else if (isActive) {
        btn.className = "btn btn-danger";
        btn.textContent = "Clock Out";
        btn.addEventListener("click", function () { emitEvent("clockOut"); });
      } else {
        btn.className = "btn btn-cyan";
        btn.textContent = "Clock In";
        btn.addEventListener("click", function () { emitEvent("clockIn", { jobId: job.id }); });
      }

      card.appendChild(top);
      card.appendChild(desc);
      card.appendChild(stats);
      card.appendChild(btn);
      grid.appendChild(card);
    });
  }

  function renderMerchant(st) {
    if (!st) return;
    el("merchant-cash").textContent = fmtMoney(st.balance && st.balance.cash);
    var tent = st.activeTent;
    el("tent-status-label").textContent = tent
      ? ("Active Tent: " + tent.shop_name + " (" + String(tent.zone_id) + ")")
      : "No active tent deployed";

    var inv = st.stallInventory || [];
    var empty = el("inventory-empty");
    var tbl = el("inventory-table");
    var tbody = el("inventory-tbody");
    tbody.innerHTML = "";
    if (inv.length === 0) {
      empty.classList.remove("hidden");
      tbl.classList.add("hidden");
    } else {
      empty.classList.add("hidden");
      tbl.classList.remove("hidden");
      inv.forEach(function (row) {
        var tr = document.createElement("tr");
        var tdType = document.createElement("td");
        tdType.textContent = row.item_type;
        var tdRec = document.createElement("td");
        tdRec.textContent = row.item_record;
        var tdQty = document.createElement("td");
        tdQty.textContent = String(row.quantity || 0);
        var tdPrice = document.createElement("td");
        var input = document.createElement("input");
        input.type = "number";
        input.value = String(row.retail_price || 0);
        input.style.width = "90px";
        tdPrice.appendChild(input);

        var tdAct = document.createElement("td");
        var saveBtn = document.createElement("button");
        saveBtn.className = "btn btn-cyan";
        saveBtn.textContent = "Save";
        saveBtn.addEventListener("click", function () {
          emitEvent("setRetailPrice", {
            stallId: row.stall_id,
            itemType: row.item_type,
            itemRecord: row.item_record,
            price: Number(input.value)
          });
        });
        tdAct.appendChild(saveBtn);

        tr.appendChild(tdType);
        tr.appendChild(tdRec);
        tr.appendChild(tdQty);
        tr.appendChild(tdPrice);
        tr.appendChild(tdAct);
        tbody.appendChild(tr);
      });
    }

    var ordersEl = el("orders-list");
    ordersEl.innerHTML = "";
    var orders = st.supplyOrders || [];
    if (orders.length === 0) {
      var none = document.createElement("div");
      none.className = "empty-state";
      none.textContent = "No supply chain orders yet.";
      ordersEl.appendChild(none);
    } else {
      orders.forEach(function (ord) {
        var card = document.createElement("div");
        card.className = "order-card";
        var info = document.createElement("div");
        info.innerHTML = "<strong>" + String(ord.order_id) + "</strong> | Status: <strong>" +
          String(ord.status) + "</strong> | Cost: " + fmtMoney((ord.wholesale_cost || 0) + (ord.delivery_fee || 0));

        var acts = document.createElement("div");
        acts.className = "order-actions";
        if (ord.status === "delivered") {
          var unpackBtn = document.createElement("button");
          unpackBtn.className = "btn btn-cyan";
          unpackBtn.textContent = "Unpack Crate";
          unpackBtn.addEventListener("click", function () { emitEvent("unpackOrder", { orderId: ord.order_id }); });
          acts.appendChild(unpackBtn);
        }
        if (ord.status === "staged_at_depot" || ord.status === "ordered") {
          var spBtn = document.createElement("button");
          spBtn.className = "btn btn-amber";
          spBtn.textContent = "Self-Pickup";
          spBtn.addEventListener("click", function () { emitEvent("selfPickupOrder", { orderId: ord.order_id }); });
          acts.appendChild(spBtn);

          var cancelBtn = document.createElement("button");
          cancelBtn.className = "btn btn-danger";
          cancelBtn.textContent = "Cancel";
          cancelBtn.addEventListener("click", function () { emitEvent("cancelOrder", { orderId: ord.order_id }); });
          acts.appendChild(cancelBtn);
        }
        card.appendChild(info);
        card.appendChild(acts);
        ordersEl.appendChild(card);
      });
    }
  }

  function renderCart() {
    var list = el("cart-items");
    list.innerHTML = "";
    var wholesale = 0;
    var cratesTotal = 0;
    Object.keys(appState.cart).forEach(function (key) {
      var entry = appState.cart[key];
      if (!entry || entry.crates <= 0) return;
      wholesale += entry.item.wholesalePrice * entry.crates;
      cratesTotal += entry.crates;

      var row = document.createElement("div");
      row.style.display = "flex";
      row.style.justifyContent = "space-between";
      row.textContent = entry.item.label + " x" + String(entry.crates);
      var rm = document.createElement("button");
      rm.className = "btn btn-ghost";
      rm.textContent = "x";
      rm.addEventListener("click", function () {
        delete appState.cart[key];
        renderCart();
      });
      row.appendChild(rm);
      list.appendChild(row);
    });
    var delivery = cratesTotal > 0 ? (60 + cratesTotal * 8) : 0;
    el("cart-wholesale").textContent = fmtMoney(wholesale);
    el("cart-delivery").textContent = fmtMoney(delivery);
    el("cart-total").textContent = fmtMoney(wholesale + delivery);
  }

  function renderWholesale(pageData) {
    appState.catalogPage = pageData || { items: [], page: 1, totalPages: 1, total: 0 };
    el("ws-page-info").textContent = "Page " + String(appState.catalogPage.page || 1) +
      " / " + String(appState.catalogPage.totalPages || 1) +
      " (" + String(appState.catalogPage.total || 0) + ")";

    var list = el("wholesale-list");
    list.innerHTML = "";
    (appState.catalogPage.items || []).forEach(function (item) {
      var row = document.createElement("div");
      row.className = "ws-item";
      var info = document.createElement("div");
      info.textContent = item.label + " [" + (item.slot || item.category || "crate") + "] - " +
        fmtMoney(item.wholesalePrice) + "/crate (" + String(item.unitsPerCrate || 1) + " units)";

      var addBtn = document.createElement("button");
      addBtn.className = "btn btn-cyan";
      addBtn.textContent = "+1 Crate";
      addBtn.addEventListener("click", function () {
        var key = item.itemType + ":" + item.id;
        if (!appState.cart[key]) {
          appState.cart[key] = { item: item, crates: 0 };
        }
        appState.cart[key].crates += 1;
        renderCart();
      });

      row.appendChild(info);
      row.appendChild(addBtn);
      list.appendChild(row);
    });
  }

  function requestCatalogPage(page) {
    emitEvent("catalogPage", {
      category: el("ws-category").value,
      slot: el("ws-slot").value,
      search: el("ws-search").value,
      page: page || 1,
      pageSize: 64
    });
  }

  // Bind UI controls
  el("btn-close-agency").addEventListener("click", closeModals);
  el("btn-close-merchant").addEventListener("click", closeModals);
  el("btn-open-merchant").addEventListener("click", function () { openModal("merchant"); });
  el("btn-open-agency").addEventListener("click", function () { openModal("agency"); });
  el("btn-clock-out").addEventListener("click", function () { emitEvent("clockOut"); });
  el("btn-spawn-fleet").addEventListener("click", function () { emitEvent("spawnFleet", { tierIndex: 1 }); });
  el("btn-return-fleet").addEventListener("click", function () { emitEvent("returnFleet"); });
  el("btn-request-npc").addEventListener("click", function () { emitEvent("requestNpcClient"); });
  el("btn-serve-npc").addEventListener("click", function () {
    var st = appState.playerState;
    emitEvent("serveNpcClient", {
      clientId: st && st.activeNpcClient ? st.activeNpcClient.clientId : null,
      minigameTier: "standard"
    });
  });
  el("btn-dismiss-npc").addEventListener("click", function () { emitEvent("dismissNpcClient"); });
  el("btn-test-minigame").addEventListener("click", function () { emitEvent("startMinigame", { gameType: "grill" }); });

  el("btn-deploy-tent").addEventListener("click", function () {
    emitEvent("deployTent", { shopName: el("tent-shop-name").value });
  });
  el("btn-pack-tent").addEventListener("click", function () {
    var st = appState.playerState;
    emitEvent("packTent", { stallId: st && st.activeTent ? st.activeTent.stall_id : null });
  });

  document.querySelectorAll(".tab").forEach(function (tabBtn) {
    tabBtn.addEventListener("click", function () {
      var target = tabBtn.getAttribute("data-tab");
      document.querySelectorAll(".tab").forEach(function (t) { t.classList.remove("active"); });
      document.querySelectorAll(".tab-pane").forEach(function (p) { p.classList.remove("active"); });
      tabBtn.classList.add("active");
      el("tab-" + target).classList.add("active");
      if (target === "wholesale") requestCatalogPage(1);
    });
  });

  el("btn-ws-refresh").addEventListener("click", function () { requestCatalogPage(1); });
  el("btn-ws-prev").addEventListener("click", function () {
    requestCatalogPage(Math.max(1, (appState.catalogPage.page || 1) - 1));
  });
  el("btn-ws-next").addEventListener("click", function () {
    requestCatalogPage(Math.min(appState.catalogPage.totalPages || 1, (appState.catalogPage.page || 1) + 1));
  });

  el("btn-submit-order").addEventListener("click", function () {
    var st = appState.playerState;
    var stall = st && (st.activeTent || st.merchantStall);
    if (!stall) return;
    var items = Object.keys(appState.cart).map(function (k) {
      var c = appState.cart[k];
      return { itemType: c.item.itemType, itemId: c.item.id, crates: c.crates };
    }).filter(function (x) { return x.crates > 0; });
    if (items.length === 0) return;

    emitEvent("createOrder", {
      stallId: stall.stall_id,
      category: stall.job_id,
      items: items
    });
    appState.cart = {};
    renderCart();
  });

  window.addEventListener("keydown", function (ev) {
    if (ev.code === "Escape" && appState.panel && !(window.CivJobsMinigameHost && window.CivJobsMinigameHost.isActive())) {
      ev.preventDefault();
      closeModals();
    }
  });

  // Inbound Lua messages
  bridge.on("civjobs:state", function (st) {
    appState.playerState = st;
    renderMiniHud(st);
    renderAgency(st);
    renderMerchant(st);
  });

  bridge.on("civjobs:ui", function (msg) {
    if (!msg) return;
    if (msg.action === "open") openModal(msg.panel);
    else if (msg.action === "close") closeModals();
  });

  bridge.on("civjobs:catalog", function (pageData) {
    renderWholesale(pageData);
  });

  bridge.on("civjobs:minigame", function (msg) {
    if (!msg || !window.CivJobsMinigameHost) return;
    if (msg.action === "open" && msg.challenge) {
      window.CivJobsMinigameHost.open(msg.challenge, function (res) {
        if (res && res.cancelled) emitEvent("cancelMinigame");
        else emitEvent("submitMinigame", res);
      });
    } else if (msg.action === "close") {
      window.CivJobsMinigameHost.close();
    }
  });

  setInterval(function () {
    var st = appState.playerState;
    if (st && st.shift && st.shift.clockInAt) {
      var now = Math.floor(Date.now() / 1000);
      el("hud-timer").textContent = fmtDuration(Math.max(0, now - st.shift.clockInAt));
    }
  }, 1000);

  bridge.ready();
  emitEvent("ready");
})();
