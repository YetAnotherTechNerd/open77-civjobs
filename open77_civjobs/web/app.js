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
    lookbookPage: { items: [], page: 1, totalPages: 1, total: 0 },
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
      if (target === "counter") renderPhase1Counter(appState.playerState);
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

  function renderPhase1Counter(st) {
    var root = el("phase1-counter-root");
    if (!root) return;
    root.innerHTML = "";
    if (!st || !st.shift || st.shift.status !== "active") {
      var off = document.createElement("div");
      off.className = "empty-state";
      off.textContent = "Clock in to access live job counter, stylist lookbook, or logistics dispatch.";
      root.appendChild(off);
      return;
    }

    var jobId = st.shift.job_id;
    var p1 = st.phase1 || {};

    if (jobId === "streetfood" && p1.streetfood) {
      (p1.streetfood.menu || []).forEach(function (dish) {
        var card = document.createElement("div");
        card.className = "order-card";
        card.innerHTML = "<div><strong>" + String(dish.label) + "</strong> ($" + String(dish.price) +
          ") | Stock: " + String(dish.ingredientStock) + "</div>";
        var acts = document.createElement("div");
        acts.className = "order-actions";
        var cookBtn = document.createElement("button");
        cookBtn.className = "btn btn-cyan";
        cookBtn.textContent = "Grill Dish";
        cookBtn.addEventListener("click", function () { emitEvent("sfCook", { dishId: dish.id }); });
        var catBtn = document.createElement("button");
        catBtn.className = "btn btn-amber";
        catBtn.textContent = "Box Catering (2x)";
        catBtn.addEventListener("click", function () { emitEvent("sfCatering", { dishId: dish.id }); });
        acts.appendChild(cookBtn);
        acts.appendChild(catBtn);
        card.appendChild(acts);
        root.appendChild(card);
      });
      (p1.streetfood.passTray || []).forEach(function (entry) {
        var card = document.createElement("div");
        card.className = "order-card";
        card.innerHTML = "<div><strong>Pass Tray: " + String(entry.label) + "</strong> [" +
          String(entry.qualityLabel) + "] ($" + String(entry.price) + ")</div>";
        var acts = document.createElement("div");
        acts.className = "order-actions";
        if (st.activeNpcClient) {
          var npcBtn = document.createElement("button");
          npcBtn.className = "btn btn-amber";
          npcBtn.textContent = "Serve NPC";
          npcBtn.addEventListener("click", function () { emitEvent("sfServeNpc", { trayEntryId: entry.trayEntryId }); });
          acts.appendChild(npcBtn);
        }
        card.appendChild(acts);
        root.appendChild(card);
      });
    } else if (jobId === "stylist" && p1.stylist) {
      var sess = p1.stylist.activeSession;
      var info = document.createElement("div");
      info.className = "order-card";
      info.textContent = sess
        ? ("Active Fitting Session #" + String(sess.sessionId) + " | Tailored: " + String(Boolean(sess.customTailored)))
        : "No active player fitting session. ALT+Click a customer near your Fitting Pad to invite.";
      if (sess) {
        var acts = document.createElement("div");
        acts.className = "order-actions";
        var tailorBtn = document.createElement("button");
        tailorBtn.className = "btn btn-amber";
        tailorBtn.textContent = "Tailoring Check";
        tailorBtn.addEventListener("click", function () { emitEvent("stylistTailor", { sessionId: sess.sessionId }); });
        var offerBtn = document.createElement("button");
        offerBtn.className = "btn btn-cyan";
        offerBtn.textContent = "Send POS Offer";
        offerBtn.addEventListener("click", function () {
          emitEvent("stylistOffer", { sessionId: sess.sessionId, commissionRate: 0.15, tip: 0 });
        });
        var endBtn = document.createElement("button");
        endBtn.className = "btn btn-danger";
        endBtn.textContent = "End Session";
        endBtn.addEventListener("click", function () { emitEvent("stylistEndSession", { sessionId: sess.sessionId }); });
        acts.appendChild(tailorBtn);
        acts.appendChild(offerBtn);
        acts.appendChild(endBtn);
        info.appendChild(acts);
      }
      root.appendChild(info);
    } else if (jobId === "retrieval" && p1.retrieval) {
      var run = p1.retrieval.activeRun;
      if (run) {
        var rCard = document.createElement("div");
        rCard.className = "order-card";
        rCard.textContent = "Active Haul: " + String(run.title) + " | Loaded: " + String(Boolean(run.loaded));
        var rActs = document.createElement("div");
        rActs.className = "order-actions";
        if (!run.loaded) {
          var lBtn = document.createElement("button");
          lBtn.className = "btn btn-amber";
          lBtn.textContent = "Load Cargo (Minigame)";
          lBtn.addEventListener("click", function () { emitEvent("retLoad", { runId: run.runId }); });
          rActs.appendChild(lBtn);
        } else {
          var cBtn = document.createElement("button");
          cBtn.className = "btn btn-cyan";
          cBtn.textContent = "Unload at Depot";
          cBtn.addEventListener("click", function () { emitEvent("retComplete", { runId: run.runId }); });
          rActs.appendChild(cBtn);
        }
        rCard.appendChild(rActs);
        root.appendChild(rCard);
      } else {
        (p1.retrieval.manifests || []).forEach(function (m) {
          var mCard = document.createElement("div");
          mCard.className = "order-card";
          mCard.textContent = String(m.title) + " ($" + String(m.payout) + ")";
          var sBtn = document.createElement("button");
          sBtn.className = "btn btn-cyan";
          sBtn.textContent = "Accept Manifest";
          sBtn.addEventListener("click", function () { emitEvent("retStart", { targetId: m.targetId }); });
          mCard.appendChild(sBtn);
          root.appendChild(mCard);
        });
      }
    } else if (jobId === "delivery" && p1.delivery) {
      var del = p1.delivery.activeDelivery;
      if (del) {
        var dCard = document.createElement("div");
        dCard.className = "order-card";
        dCard.textContent = "Active Delivery: " + String(del.title) + " | Verified: " + String(Boolean(del.handoffVerified));
        var dActs = document.createElement("div");
        dActs.className = "order-actions";
        if (!del.handoffVerified) {
          var hBtn = document.createElement("button");
          hBtn.className = "btn btn-amber";
          hBtn.textContent = "Scan & Hand-Off";
          hBtn.addEventListener("click", function () { emitEvent("delHandOff", { deliveryId: del.deliveryId }); });
          dActs.appendChild(hBtn);
        }
        var finBtn = document.createElement("button");
        finBtn.className = "btn btn-cyan";
        finBtn.textContent = "Drop on Mat";
        finBtn.addEventListener("click", function () { emitEvent("delComplete", { deliveryId: del.deliveryId }); });
        dActs.appendChild(finBtn);
        dCard.appendChild(dActs);
        root.appendChild(dCard);
      } else {
        (p1.delivery.deliveries || []).forEach(function (d) {
          var card = document.createElement("div");
          card.className = "order-card";
          card.textContent = String(d.title) + " ($" + String(d.payout) + ")";
          var btn = document.createElement("button");
          btn.className = "btn btn-cyan";
          btn.textContent = "Claim Delivery";
          btn.addEventListener("click", function () { emitEvent("delStart", { targetId: d.targetId }); });
          card.appendChild(btn);
          root.appendChild(card);
        });
      }
    } else if (jobId === "utility" && st.phase2 && st.phase2.utility) {
      var uState = st.phase2.utility;
      var fault = uState.activeFault;
      if (fault) {
        var fCard = document.createElement("div");
        fCard.className = "order-card";
        fCard.textContent = "Active Fault: " + String(fault.label) + " ($" + String(fault.payout) + ")";
        var fActs = document.createElement("div");
        fActs.className = "order-actions";
        if (fault.kind === "coop_substation") {
          var b1 = document.createElement("button");
          b1.className = "btn btn-amber";
          b1.textContent = "Lock Terminal #1";
          b1.addEventListener("click", function () { emitEvent("utilSyncBreaker", { faultId: fault.faultId, terminalIndex: 1 }); });
          var b2 = document.createElement("button");
          b2.className = "btn btn-cyan";
          b2.textContent = "Lock Terminal #2";
          b2.addEventListener("click", function () { emitEvent("utilSyncBreaker", { faultId: fault.faultId, terminalIndex: 2 }); });
          fActs.appendChild(b1);
          fActs.appendChild(b2);
        } else {
          var calBtn = document.createElement("button");
          calBtn.className = "btn btn-cyan";
          calBtn.textContent = "Calibrate Circuit";
          calBtn.addEventListener("click", function () { emitEvent("utilCalibrate", { faultId: fault.faultId }); });
          fActs.appendChild(calBtn);
        }
        fCard.appendChild(fActs);
        root.appendChild(fCard);
      } else {
        (uState.faults || []).forEach(function (f) {
          var card = document.createElement("div");
          card.className = "order-card";
          card.textContent = String(f.label) + " [" + String(f.district) + "] ($" + String(f.payout) + ")";
          var btn = document.createElement("button");
          btn.className = "btn btn-cyan";
          btn.textContent = "Accept Fault";
          btn.addEventListener("click", function () { emitEvent("utilClaim", { faultId: f.faultId }); });
          card.appendChild(btn);
          root.appendChild(card);
        });
      }
    } else if (jobId === "cab" && st.phase2 && st.phase2.cab) {
      var cState = st.phase2.cab;
      var ctrl = document.createElement("div");
      ctrl.className = "order-card";
      ctrl.textContent = "Cab Dispatch: " + (cState.available ? "AVAILABLE FOR HAILS" : "PAUSED");
      var tBtn = document.createElement("button");
      tBtn.className = cState.available ? "btn btn-danger" : "btn btn-cyan";
      tBtn.textContent = cState.available ? "Pause Dispatch" : "Go Available";
      tBtn.addEventListener("click", function () { emitEvent("cabToggleAvail", { available: !cState.available }); });
      ctrl.appendChild(tBtn);
      root.appendChild(ctrl);

      var ride = cState.activeRide;
      if (ride) {
        var rCard = document.createElement("div");
        rCard.className = "order-card";
        rCard.textContent = "Ride #" + String(ride.rideId) + " [" + String(ride.status) + "] | " +
          String(Math.round(ride.distanceMeters || 0)) + "m | Fare: $" + String(ride.currentFare || 0);
        var rActs = document.createElement("div");
        rActs.className = "order-actions";
        if (ride.status === "en_route") {
          var smBtn = document.createElement("button");
          smBtn.className = "btn btn-amber";
          smBtn.textContent = "Start Meter";
          smBtn.addEventListener("click", function () { emitEvent("cabStartMeter", { rideId: ride.rideId }); });
          rActs.appendChild(smBtn);
        } else {
          var crBtn = document.createElement("button");
          crBtn.className = "btn btn-cyan";
          crBtn.textContent = "Complete Ride";
          crBtn.addEventListener("click", function () { emitEvent("cabCompleteRide", { rideId: ride.rideId, tip: 0 }); });
          rActs.appendChild(crBtn);
        }
        var xBtn = document.createElement("button");
        xBtn.className = "btn btn-danger";
        xBtn.textContent = "Cancel";
        xBtn.addEventListener("click", function () { emitEvent("cabCancelRide", { rideId: ride.rideId }); });
        rActs.appendChild(xBtn);
        rCard.appendChild(rActs);
        root.appendChild(rCard);
      } else {
        (cState.hails || []).forEach(function (h) {
          var hCard = document.createElement("div");
          hCard.className = "order-card";
          hCard.textContent = "Hail: " + String(h.passengerName) + " -> " + String(h.destLabel);
          var aBtn = document.createElement("button");
          aBtn.className = "btn btn-cyan";
          aBtn.textContent = "Accept Hail";
          aBtn.addEventListener("click", function () { emitEvent("cabAcceptHail", { hailId: h.hailId }); });
          hCard.appendChild(aBtn);
          root.appendChild(hCard);
        });
      }
    } else if (jobId === "industrial" && st.phase3 && st.phase3.industrial) {
      var iState = st.phase3.industrial;

      // 1. Sanitation Route controls
      var route = iState.activeRoute;
      if (route) {
        var sCard = document.createElement("div");
        sCard.className = "order-card";
        sCard.textContent = "Sanitation Route: " + String(route.label) + " | Bags: " +
          String(route.bags || 0) + "/" + String(route.totalStops || 0);
        var sActs = document.createElement("div");
        sActs.className = "order-actions";
        if ((route.bags || 0) < (route.totalStops || 0)) {
          var colBtn = document.createElement("button");
          colBtn.className = "btn btn-amber";
          colBtn.textContent = "Collect Next Stop";
          colBtn.addEventListener("click", function () { emitEvent("indCollectDumpster", {}); });
          sActs.appendChild(colBtn);
        }
        if ((route.bags || 0) > 0) {
          var tipBtn = document.createElement("button");
          tipBtn.className = "btn btn-cyan";
          tipBtn.textContent = "Tip at Reclamation";
          tipBtn.addEventListener("click", function () { emitEvent("indTipWaste", {}); });
          sActs.appendChild(tipBtn);
        }
        sCard.appendChild(sActs);
        root.appendChild(sCard);
      } else {
        (iState.routes || []).forEach(function (rt) {
          var rtCard = document.createElement("div");
          rtCard.className = "order-card";
          rtCard.textContent = "Sanitation: " + String(rt.label) + " (" + String((rt.stops || []).length) + " stops)";
          var stBtn = document.createElement("button");
          stBtn.className = "btn btn-cyan";
          stBtn.textContent = "Start Route";
          stBtn.addEventListener("click", function () { emitEvent("indStartSanitation", { routeId: rt.id }); });
          rtCard.appendChild(stBtn);
          root.appendChild(rtCard);
        });
      }

      // 2. Salvage Tools & Scrap Yard
      var ts = iState.toolState || {};
      var tools = ts.tools || {};
      var torch = tools.tool_cutting_torch || { durability: 100, maxDurability: 100 };
      var pry = tools.tool_crowbar || { durability: 100, maxDurability: 100 };
      var tCard = document.createElement("div");
      tCard.className = "order-card";
      tCard.textContent = "Salvage Kit | Torch: " + String(torch.durability) + "% | Prybar: " +
        String(pry.durability) + "% | Scrap: " + String(ts.scrapUnits || 0) + " units";
      var tActs = document.createElement("div");
      tActs.className = "order-actions";
      if (torch.durability < torch.maxDurability) {
        var repT = document.createElement("button");
        repT.className = "btn btn-amber";
        repT.textContent = "Repair Torch";
        repT.addEventListener("click", function () { emitEvent("indRepairTool", { toolId: "tool_cutting_torch" }); });
        tActs.appendChild(repT);
      }
      if (pry.durability < pry.maxDurability) {
        var repP = document.createElement("button");
        repP.className = "btn btn-amber";
        repP.textContent = "Repair Prybar";
        repP.addEventListener("click", function () { emitEvent("indRepairTool", { toolId: "tool_crowbar" }); });
        tActs.appendChild(repP);
      }
      if ((ts.scrapUnits || 0) > 0) {
        var sellBtn = document.createElement("button");
        sellBtn.className = "btn btn-cyan";
        sellBtn.textContent = "Sell Scrap";
        sellBtn.addEventListener("click", function () { emitEvent("indSellScrap", {}); });
        tActs.appendChild(sellBtn);
      }
      tCard.appendChild(tActs);
      root.appendChild(tCard);

      (iState.wrecks || []).forEach(function (w) {
        var wCard = document.createElement("div");
        wCard.className = "order-card";
        wCard.textContent = "Wreck: " + String(w.label) + " [" + String(w.status) + "]";
        if (w.status === "ready") {
          var cutBtn = document.createElement("button");
          cutBtn.className = "btn btn-amber";
          cutBtn.textContent = "Torch Cut (Minigame)";
          cutBtn.addEventListener("click", function () { emitEvent("indSalvageCut", { wreckId: w.id, toolId: "tool_cutting_torch" }); });
          wCard.appendChild(cutBtn);
        }
        root.appendChild(wCard);
      });

      // 3. Vehicle Recovery & Roadside Refuel
      var rec = iState.activeRecovery;
      if (rec) {
        var recCard = document.createElement("div");
        recCard.className = "order-card";
        recCard.textContent = "Active Recovery [" + String(rec.kind) + " / " + String(rec.status) + "]: " + String(rec.label);
        var recActs = document.createElement("div");
        recActs.className = "order-actions";
        if (rec.kind === "refuel") {
          var rfBtn = document.createElement("button");
          rfBtn.className = "btn btn-cyan";
          rfBtn.textContent = "Roadside Refuel";
          rfBtn.addEventListener("click", function () { emitEvent("indRefuel", { callId: rec.callId }); });
          recActs.appendChild(rfBtn);
        } else if (rec.status === "claimed") {
          var whBtn = document.createElement("button");
          whBtn.className = "btn btn-amber";
          whBtn.textContent = "Winch Hook (Minigame)";
          whBtn.addEventListener("click", function () { emitEvent("indWinchHook", { callId: rec.callId }); });
          recActs.appendChild(whBtn);
        } else if (rec.status === "loaded") {
          var delBtn = document.createElement("button");
          delBtn.className = "btn btn-cyan";
          delBtn.textContent = "Deliver to Depot";
          delBtn.addEventListener("click", function () { emitEvent("indDeliverRecovery", { callId: rec.callId }); });
          recActs.appendChild(delBtn);
        }
        recCard.appendChild(recActs);
        root.appendChild(recCard);
      } else {
        (iState.recoveryCalls || []).forEach(function (c) {
          var cCard = document.createElement("div");
          cCard.className = "order-card";
          cCard.textContent = "Recovery [" + String(c.kind) + "]: " + String(c.label);
          var clBtn = document.createElement("button");
          clBtn.className = "btn btn-cyan";
          clBtn.textContent = "Claim Call";
          clBtn.addEventListener("click", function () { emitEvent("indClaimRecovery", { callId: c.callId }); });
          cCard.appendChild(clBtn);
          root.appendChild(cCard);
        });
      }
    }
  }

  // Inbound Lua messages
  bridge.on("civjobs:state", function (st) {
    appState.playerState = st;
    renderMiniHud(st);
    renderAgency(st);
    renderMerchant(st);
    renderPhase1Counter(st);
  });

  bridge.on("civjobs:lookbook", function (pageData) {
    appState.lookbookPage = pageData || { items: [], page: 1, totalPages: 1, total: 0 };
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
