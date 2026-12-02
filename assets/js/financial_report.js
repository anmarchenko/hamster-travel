const FinancialReport = {
  mounted() {
    this.onToggle = () => this.renderChart();
    this.el.addEventListener('toggle', this.onToggle);
    this.themeObserver = new MutationObserver(() => this.renderChart());
    this.themeObserver.observe(document.documentElement, { attributes: true, attributeFilter: ['class'] });
    this.renderChart();
  },

  updated() { this.renderChart(); },
  reconnected() { this.renderChart(); },

  async renderChart() {
    if (!this.el.open || this.disposed) return;
    // Load the visualization library only when the report is first opened.
    if (!this.library) {
      this.library = import('chart.js').then(module => {
        module.Chart.register(module.DoughnutController, module.ArcElement, module.Tooltip);
        return module.Chart;
      }).catch(() => {
        this.library = null;
        return null;
      });
    }
    const Chart = await this.library;
    if (!Chart || this.disposed || !this.el.open) return;
    const canvas = this.el.querySelector('[data-report-chart]');
    if (!canvas) return;
    const data = JSON.parse(this.el.dataset.chart);
    const dark = document.documentElement.classList.contains('dark');
    const signature = JSON.stringify([data, dark]);
    if (this.signature === signature && this.chart?.canvas === canvas) {
      this.chart.resize();
      return;
    }
    this.signature = signature;
    this.chart?.destroy();
    const color = dark ? '#d4d4d8' : '#52525b';
    const surface = dark ? '#292929' : '#ffffff';
    const format = new Intl.NumberFormat(data.locale, { style: 'currency', currency: data.currency });
    const compactFormat = new Intl.NumberFormat(data.locale, {
      style: 'currency', currency: data.currency, notation: 'compact', maximumFractionDigits: 1,
    });
    const percent = new Intl.NumberFormat(data.locale, { style: 'percent', maximumFractionDigits: 1 });
    const palette = dark
      ? { travel: '#5eead4', activities: '#fdba9a', other: '#c4b5fd' }
      : { travel: '#16988d', activities: '#e07b59', other: '#9471ca' };
    // Area shares use positive totals; the headline retains the net trip total.
    const entries = data.budget.flatMap((amount, index) => amount > 0
      ? [{ amount, label: data.labels[index], color: palette[data.families[index]], index }]
      : []);
    const total = entries.reduce((sum, entry) => sum + entry.amount, 0);
    canvas.setAttribute('aria-label', data.description);
    let note = canvas.parentElement.querySelector('[data-area-note]');
    if (data.budget.some(amount => amount < 0)) {
      if (!note) {
        note = document.createElement('p');
        note.dataset.areaNote = '';
        note.className = 'absolute bottom-0 text-xs text-zinc-500 dark:text-zinc-400';
        canvas.parentElement.append(note);
      }
      note.textContent = data.area_note;
    } else {
      note?.remove();
    }
    this.chart = new Chart(canvas, {
      type: 'doughnut',
      data: {
        labels: entries.map(entry => entry.label),
        datasets: [{
          data: entries.map(entry => entry.amount),
          backgroundColor: entries.map(entry => entry.color),
          borderColor: surface,
          borderWidth: 3,
          borderRadius: 5,
          spacing: 2,
        }],
      },
      plugins: [{
        id: 'categoryLabels',
        afterDatasetsDraw(chart) {
          const { ctx } = chart;
          ctx.save();
          ctx.textAlign = 'center';
          ctx.textBaseline = 'middle';
          chart.getDatasetMeta(0).data.forEach((arc, index) => {
            const entry = entries[index];
            if (entry.amount / total < 0.08) return;
            const point = arc.tooltipPosition();
            // Measure each line against the slice so labels stay inside the ring at any size.
            const availableWidth = (y, fontSize) => {
              const halfHeight = fontSize / 2 + 3;
              let halfWidth = 0;
              while (halfWidth < arc.outerRadius && [-1, 1].every(xDirection =>
                [-1, 1].every(yDirection => arc.inRange(
                  point.x + xDirection * (halfWidth + 3), y + yDirection * halfHeight,
                )))) halfWidth += 1;
              return Math.max(0, halfWidth * 2 - 2);
            };
            let fontSize = 12;
            let amount = format.format(entry.amount);
            while (fontSize > 10) {
              ctx.font = `600 ${fontSize}px sans-serif`;
              const amountFits = ctx.measureText(amount).width <= availableWidth(point.y, fontSize);
              ctx.font = `bold ${fontSize}px sans-serif`;
              const labelFits = ctx.measureText(entry.label).width <=
                availableWidth(point.y - fontSize - 3, fontSize);
              ctx.font = `${fontSize - 1}px sans-serif`;
              const shareFits = ctx.measureText(percent.format(entry.amount / total)).width <=
                availableWidth(point.y + fontSize + 3, fontSize - 1);
              if (amountFits && labelFits && shareFits) break;
              fontSize -= 1;
            }
            ctx.font = `600 ${fontSize}px sans-serif`;
            if (ctx.measureText(amount).width > availableWidth(point.y, fontSize)) {
              amount = compactFormat.format(entry.amount);
            }
            if (ctx.measureText(amount).width > availableWidth(point.y, fontSize)) return;
            const lineHeight = fontSize + 3;
            const labelWidth = availableWidth(point.y - lineHeight, fontSize);
            ctx.font = `bold ${fontSize}px sans-serif`;
            let label = entry.label;
            while (label.length > 1 && ctx.measureText(label).width > labelWidth) {
              label = `${label.replace(/…$/, '').slice(0, -1)}…`;
            }
            if (ctx.measureText(label).width > labelWidth) return;
            const share = percent.format(entry.amount / total);
            ctx.font = `${fontSize - 1}px sans-serif`;
            if (ctx.measureText(share).width > availableWidth(point.y + lineHeight, fontSize - 1)) return;
            ctx.fillStyle = dark ? '#27272a' : '#fff';
            ctx.font = `bold ${fontSize}px sans-serif`;
            ctx.fillText(label, point.x, point.y - lineHeight);
            ctx.font = `600 ${fontSize}px sans-serif`;
            ctx.fillText(amount, point.x, point.y);
            ctx.font = `${fontSize - 1}px sans-serif`;
            ctx.fillText(share, point.x, point.y + lineHeight);
          });
          const { left, right, top, bottom } = chart.chartArea;
          ctx.fillStyle = color;
          ctx.font = 'bold 16px sans-serif';
          ctx.fillText(format.format(data.total), (left + right) / 2, (top + bottom) / 2);
          ctx.restore();
        },
      }],
      options: {
        responsive: true,
        maintainAspectRatio: false,
        animation: false,
        cutout: '50%',
        plugins: {
          legend: { display: false },
          tooltip: {
            backgroundColor: dark ? '#ffffff' : '#18181b',
            bodyColor: dark ? '#18181b' : '#ffffff',
            borderColor: dark ? '#d4d4d8' : '#ffffff',
            borderWidth: 1,
            padding: 12,
            cornerRadius: 10,
            caretPadding: 10,
            bodyFont: { size: 13, lineHeight: 1.4 },
            boxPadding: 5,
            usePointStyle: true,
            callbacks: {
            title: () => '',
            label: ctx => {
              const entry = entries[ctx.dataIndex];
              const labels = [`${entry.label}: ${format.format(entry.amount)} (${percent.format(entry.amount / total)})`];
              if (data.compare[entry.index]) {
                labels.push(`${data.budget_label}: ${format.format(entry.amount)}`);
                labels.push(`${data.recorded_label}: ${format.format(data.recorded[entry.index])}`);
              }
              return labels;
            },
          } },
        },
      },
    });
    canvas.dataset.chartReady = 'true';
  },

  destroyed() {
    this.disposed = true;
    this.el.removeEventListener('toggle', this.onToggle);
    this.themeObserver.disconnect();
    this.chart?.destroy();
  },
};

export default { FinancialReport };
