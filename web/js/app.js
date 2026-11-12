import { formatCopperHTML, formatCopperText } from './currency.js';
import { calculateBatchSimulation } from './engine.js';
import { SIMULATOR_PRESETS } from './presets.js';

const els = {
  presetSelect: document.getElementById('presetSelect'),
  presetDesc: document.getElementById('presetDesc'),
  itemNameInput: document.getElementById('itemNameInput'),
  baseCostInput: document.getElementById('baseCostInput'),
  baseCostPreview: document.getElementById('baseCostPreview'),
  unitBuyoutInput: document.getElementById('unitBuyoutInput'),
  unitBuyoutPreview: document.getElementById('unitBuyoutPreview'),
  effectiveCostPreview: document.getElementById('effectiveCostPreview'),
  repDiscountGroup: document.getElementById('repDiscountGroup'),
  totalQtyInput: document.getElementById('totalQtyInput'),
  maxStackInput: document.getElementById('maxStackInput'),
  postingSizeInput: document.getElementById('postingSizeInput'),
  depositUnitInput: document.getElementById('depositUnitInput'),
  depositUnitPreview: document.getElementById('depositUnitPreview'),
  minDepositInput: document.getElementById('minDepositInput'),
  minDepositPreview: document.getElementById('minDepositPreview'),
  targetRoiInput: document.getElementById('targetRoiInput'),
  ahCutGroup: document.getElementById('ahCutGroup'),
  durationGroup: document.getElementById('durationGroup'),
  riskPeriodsInput: document.getElementById('riskPeriodsInput'),
  riskPeriodsLabel: document.getElementById('riskPeriodsLabel'),

  activeItemTitle: document.getElementById('activeItemTitle'),
  summaryHeadline: document.getElementById('summaryHeadline'),
  test61Btn: document.getElementById('test61Btn'),
  reset62Btn: document.getElementById('reset62Btn'),

  kpiLockedCapital: document.getElementById('kpiLockedCapital'),
  kpiCapitalSub: document.getElementById('kpiCapitalSub'),
  kpiProfit0Card: document.getElementById('kpiProfit0Card'),
  kpiNetProfit0: document.getElementById('kpiNetProfit0'),
  kpiProfit0Sub: document.getElementById('kpiProfit0Sub'),
  kpiProfitRCard: document.getElementById('kpiProfitRCard'),
  kpiRiskCountLabel: document.getElementById('kpiRiskCountLabel'),
  kpiNetProfitR: document.getElementById('kpiNetProfitR'),
  kpiProfitRSub: document.getElementById('kpiProfitRSub'),

  statBe0Unit: document.getElementById('statBe0Unit'),
  statBe0Stack: document.getElementById('statBe0Stack'),
  beRiskLabel: document.getElementById('beRiskLabel'),
  statBeRUnit: document.getElementById('statBeRUnit'),
  statBeRStack: document.getElementById('statBeRStack'),
  targetRoiLabel: document.getElementById('targetRoiLabel'),
  targetRiskLabel: document.getElementById('targetRiskLabel'),
  statTargetUnit: document.getElementById('statTargetUnit'),
  statTargetStack: document.getElementById('statTargetStack'),
  statRecoveryRatio: document.getElementById('statRecoveryRatio'),
  statRecoverySub: document.getElementById('statRecoverySub'),

  fullStackBadge: document.getElementById('fullStackBadge'),
  fullStackMeta: document.getElementById('fullStackMeta'),
  remainderBadge: document.getElementById('remainderBadge'),
  remainderMeta: document.getElementById('remainderMeta'),
  remainderAlert: document.getElementById('remainderAlert'),
  remainderAlertText: document.getElementById('remainderAlertText'),
  snapFullStacksBtn: document.getElementById('snapFullStacksBtn'),

  riskMatrixBody: document.getElementById('riskMatrixBody'),
};

const state = {
  ...SIMULATOR_PRESETS[0].params,
};

function setSegmentedActive(container, attr, value) {
  const buttons = container.querySelectorAll('.seg-btn');
  for (const btn of buttons) {
    btn.classList.toggle('active', Number(btn.dataset[attr]) === Number(value));
  }
}

function syncInputsFromState() {
  els.itemNameInput.value = state.itemName;
  els.baseCostInput.value = state.baseCost;
  els.unitBuyoutInput.value = state.unitBuyoutPrice;
  els.totalQtyInput.value = state.totalQuantity;
  els.maxStackInput.value = state.maxStackSize;
  els.postingSizeInput.value = state.targetPostingSize;
  els.depositUnitInput.value = state.depositUnitCost;
  els.minDepositInput.value = state.minAuctionDeposit;
  els.targetRoiInput.value = state.targetRoiPct;
  els.riskPeriodsInput.value = state.riskPeriods;

  setSegmentedActive(els.repDiscountGroup, 'rep', state.repDiscountPct);
  setSegmentedActive(els.ahCutGroup, 'cut', state.ahCutPct);
  setSegmentedActive(els.durationGroup, 'dur', state.durationMultiplier);
}

function applyPreset(presetId) {
  const preset = SIMULATOR_PRESETS.find((p) => p.id === presetId) || SIMULATOR_PRESETS[0];
  Object.assign(state, preset.params);
  els.presetSelect.value = preset.id;
  els.presetDesc.textContent = preset.description;
  syncInputsFromState();
  render();
}

function render() {
  const sim = calculateBatchSimulation(state);
  const { inputs, effectiveUnitCost, stackSplit, capital, profit, pricing, riskMatrix } = sim;

  // Input previews
  els.baseCostPreview.textContent = formatCopperText(inputs.baseCost);
  els.unitBuyoutPreview.textContent = formatCopperText(inputs.unitBuyoutPrice);
  els.effectiveCostPreview.textContent = `Effective: ${formatCopperText(effectiveUnitCost)} / unit`;
  els.depositUnitPreview.textContent = formatCopperText(inputs.depositUnitCost);
  els.minDepositPreview.textContent = formatCopperText(inputs.minAuctionDeposit);
  els.riskPeriodsLabel.textContent = String(inputs.riskPeriods);

  // Header
  els.activeItemTitle.textContent = state.itemName || 'Custom Item';
  els.summaryHeadline.textContent =
    `${inputs.totalQuantity} units -> ${stackSplit.totalAuctionsCreated} auctions | ` +
    `Gross ${formatCopperText(profit.grossRevenue)} - ${inputs.ahCutPct}% Cut (${formatCopperText(profit.ahCut)}) = ` +
    `Net Payout ${formatCopperText(profit.netPayout0)}`;

  // KPIs
  els.kpiLockedCapital.innerHTML = formatCopperHTML(capital.totalLockedCapital);
  els.kpiCapitalSub.innerHTML =
    `Cost: ${formatCopperHTML(capital.totalMaterialCost, { compact: true })} + ` +
    `Deposit: ${formatCopperHTML(capital.upfrontDeposit, { compact: true })}`;

  els.kpiNetProfit0.innerHTML = formatCopperHTML(profit.netProfit0, { showPlus: true });
  els.kpiNetProfit0.className = `kpi-value ${profit.netProfit0 >= 0 ? 'text-profit' : 'text-loss'}`;
  els.kpiProfit0Card.className = `kpi-card ${profit.netProfit0 >= 0 ? 'is-profit' : 'is-loss'}`;
  els.kpiProfit0Sub.textContent =
    `ROI: ${profit.roiPct0 >= 0 ? '+' : ''}${profit.roiPct0.toFixed(2)}% | ` +
    `Margin: ${profit.marginPct0.toFixed(2)}% | ${profit.unitNetProfit0 >= 0 ? '+' : ''}${profit.unitNetProfit0.toFixed(1)}c/unit`;

  els.kpiRiskCountLabel.textContent = String(inputs.riskPeriods);
  els.kpiNetProfitR.innerHTML = formatCopperHTML(profit.netProfitR, { showPlus: true });
  els.kpiNetProfitR.className = `kpi-value ${profit.netProfitR >= 0 ? 'text-profit' : 'text-loss'}`;
  els.kpiProfitRCard.className = `kpi-card ${profit.netProfitR >= 0 ? 'is-profit' : 'is-loss'}`;
  els.kpiProfitRSub.textContent =
    `ROI: ${profit.roiPctR >= 0 ? '+' : ''}${profit.roiPctR.toFixed(2)}% | ` +
    `Lost Deposits: ${formatCopperText(inputs.riskPeriods * capital.upfrontDeposit)}`;

  // Break-Even & Target Strip
  els.statBe0Unit.innerHTML = formatCopperHTML(pricing.unitBreakEven0);
  els.statBe0Stack.innerHTML = `Stack (${inputs.targetPostingSize}x): ${formatCopperHTML(pricing.stackBreakEven0, { compact: true })}`;

  els.beRiskLabel.textContent = String(inputs.riskPeriods);
  els.statBeRUnit.innerHTML = formatCopperHTML(pricing.unitBreakEvenR);
  els.statBeRStack.innerHTML = `Stack (${inputs.targetPostingSize}x): ${formatCopperHTML(pricing.stackBreakEvenR, { compact: true })}`;

  els.targetRoiLabel.textContent = String(inputs.targetRoiPct);
  els.targetRiskLabel.textContent = String(inputs.riskPeriods);
  els.statTargetUnit.innerHTML = formatCopperHTML(pricing.unitTargetPriceR);
  els.statTargetStack.innerHTML = `Stack (${inputs.targetPostingSize}x): ${formatCopperHTML(pricing.stackTargetPriceR, { compact: true })}`;

  if (Number.isFinite(pricing.recoveryRatio)) {
    els.statRecoveryRatio.textContent = `${pricing.recoveryRatio.toFixed(2)}x`;
    els.statRecoveryRatio.className = `mini-stat-value ${pricing.recoveryRatio > 2 ? 'text-warn' : 'text-profit'}`;
    els.statRecoverySub.textContent = 'Successful batches to recover 1 expiration';
  } else {
    els.statRecoveryRatio.textContent = 'N/A';
    els.statRecoveryRatio.className = 'mini-stat-value text-loss';
    els.statRecoverySub.textContent = 'Unprofitable even at 0 expirations';
  }

  // Visual Stack Split
  els.fullStackBadge.textContent = `${stackSplit.fullStacksCount} x ${stackSplit.targetPostingSize} units`;
  els.fullStackMeta.innerHTML =
    `<div class="split-meta-row"><span>Deposit per Full Stack</span><span>${formatCopperHTML(stackSplit.fullStackDeposit)}</span></div>` +
    `<div class="split-meta-row"><span>Effective Deposit / Unit</span><span>${stackSplit.fullStackUnitDeposit.toFixed(1)}c</span></div>` +
    `<div class="split-meta-row"><span>Subtotal Deposit</span><span>${formatCopperHTML(stackSplit.fullStacksCount * stackSplit.fullStackDeposit)}</span></div>`;

  if (stackSplit.remainderCount > 0) {
    els.remainderBadge.textContent = `1 x ${stackSplit.remainderCount} units`;
    els.remainderBadge.className = `badge ${stackSplit.hitsRemainderMinFloor ? 'badge-risk' : 'badge-arbitrage'}`;
    els.remainderMeta.innerHTML =
      `<div class="split-meta-row"><span>Remainder Deposit</span><span>${formatCopperHTML(stackSplit.remainderStackDeposit)}</span></div>` +
      `<div class="split-meta-row"><span>Effective Deposit / Unit</span><span>${stackSplit.remainderUnitDeposit.toFixed(1)}c</span></div>` +
      `<div class="split-meta-row"><span>Min Floor (${formatCopperText(stackSplit.minAuctionDeposit)})</span><span>${stackSplit.hitsRemainderMinFloor ? 'PENALTY HIT' : 'Optimal'}</span></div>`;
  } else {
    els.remainderBadge.textContent = '0 remainder';
    els.remainderBadge.className = 'badge badge-profit';
    els.remainderMeta.innerHTML =
      '<div class="split-meta-row"><span>Clean Split</span><span>Zero leftover deposit waste</span></div>';
  }

  // Smart Risk Alert
  if (stackSplit.singleRemainderAlert || stackSplit.hitsRemainderMinFloor) {
    const floorPct = Math.round(
      ((stackSplit.remainderUnitDeposit - stackSplit.effectiveUnitDeposit) /
        Math.max(1, stackSplit.effectiveUnitDeposit)) *
        100,
    );
    els.remainderAlert.classList.remove('hidden');
    els.remainderAlertText.innerHTML =
      `<strong>Remainder Deposit Floor Warning:</strong> Posting a partial stack of ` +
      `<strong>${stackSplit.remainderCount}</strong> hits the ${formatCopperText(stackSplit.minAuctionDeposit)} ` +
      `minimum deposit floor (${stackSplit.remainderUnitDeposit.toFixed(1)}c/unit, +${floorPct}% risk per unit). ` +
      `Consider selling only full stacks or holding the remainder.`;
    if (stackSplit.recommendedFullStackQty > 0) {
      els.snapFullStacksBtn.style.display = 'inline-flex';
      els.snapFullStacksBtn.textContent = `Snap to Full Stacks (${stackSplit.recommendedFullStackQty})`;
    } else {
      els.snapFullStacksBtn.style.display = 'none';
    }
  } else {
    els.remainderAlert.classList.add('hidden');
  }

  // Multi-Period Risk Matrix
  els.riskMatrixBody.innerHTML = riskMatrix
    .map((row) => {
      const cls = row.netProfit >= 0 ? 'text-profit' : 'text-loss';
      const rowCls = row.isSelected ? 'row-selected' : '';
      return `
        <tr class="${rowCls}">
          <td><strong>${row.riskPeriods}x</strong> ${row.riskPeriods === 0 ? '(Instant Sale)' : 'Expired'}</td>
          <td class="num">${formatCopperHTML(row.cumulativeDepositLost)}</td>
          <td class="num ${cls}">${formatCopperHTML(row.netProfit, { showPlus: true })}</td>
          <td class="num ${cls}">${row.roiPct >= 0 ? '+' : ''}${row.roiPct.toFixed(2)}%</td>
          <td class="num ${cls}">${row.marginPct.toFixed(2)}%</td>
          <td class="num">${formatCopperHTML(row.unitBreakEven)}</td>
          <td class="num">${formatCopperHTML(row.stackBreakEven)}</td>
        </tr>
      `;
    })
    .join('');
}

function initEvents() {
  for (const preset of SIMULATOR_PRESETS) {
    const opt = document.createElement('option');
    opt.value = preset.id;
    opt.textContent = preset.label;
    els.presetSelect.appendChild(opt);
  }

  els.presetSelect.addEventListener('change', (e) => applyPreset(e.target.value));

  const bindNum = (el, key, min = 0) => {
    el.addEventListener('input', () => {
      const parsed = Math.floor(Number(el.value));
      state[key] = Number.isFinite(parsed) ? Math.max(min, parsed) : min;
      if (key === 'maxStackSize' && state.targetPostingSize > state.maxStackSize) {
        state.targetPostingSize = state.maxStackSize;
        els.postingSizeInput.value = state.targetPostingSize;
      }
      if (key === 'targetPostingSize' && state.targetPostingSize > state.maxStackSize) {
        state.targetPostingSize = state.maxStackSize;
        el.value = state.targetPostingSize;
      }
      render();
    });
  };

  els.itemNameInput.addEventListener('input', () => {
    state.itemName = els.itemNameInput.value;
    render();
  });

  bindNum(els.baseCostInput, 'baseCost', 0);
  bindNum(els.unitBuyoutInput, 'unitBuyoutPrice', 0);
  bindNum(els.totalQtyInput, 'totalQuantity', 1);
  bindNum(els.maxStackInput, 'maxStackSize', 1);
  bindNum(els.postingSizeInput, 'targetPostingSize', 1);
  bindNum(els.depositUnitInput, 'depositUnitCost', 0);
  bindNum(els.minDepositInput, 'minAuctionDeposit', 0);
  bindNum(els.targetRoiInput, 'targetRoiPct', 0);
  bindNum(els.riskPeriodsInput, 'riskPeriods', 0);

  els.repDiscountGroup.addEventListener('click', (e) => {
    const btn = e.target.closest('.seg-btn');
    if (!btn) return;
    state.repDiscountPct = Number(btn.dataset.rep);
    setSegmentedActive(els.repDiscountGroup, 'rep', state.repDiscountPct);
    render();
  });

  els.ahCutGroup.addEventListener('click', (e) => {
    const btn = e.target.closest('.seg-btn');
    if (!btn) return;
    state.ahCutPct = Number(btn.dataset.cut);
    setSegmentedActive(els.ahCutGroup, 'cut', state.ahCutPct);
    render();
  });

  els.durationGroup.addEventListener('click', (e) => {
    const btn = e.target.closest('.seg-btn');
    if (!btn) return;
    state.durationMultiplier = Number(btn.dataset.dur);
    setSegmentedActive(els.durationGroup, 'dur', state.durationMultiplier);
    render();
  });

  els.snapFullStacksBtn.addEventListener('click', () => {
    const fullQty = Math.floor(state.totalQuantity / state.targetPostingSize) * state.targetPostingSize;
    if (fullQty > 0) {
      state.totalQuantity = fullQty;
      els.totalQtyInput.value = fullQty;
      render();
    }
  });

  els.test61Btn.addEventListener('click', () => applyPreset('rune_teleportation_61'));
  els.reset62Btn.addEventListener('click', () => applyPreset('rune_teleportation'));
}

initEvents();
applyPreset('rune_teleportation');
