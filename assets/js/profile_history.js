let library;

function loadChart() {
  if (!library) {
    library = import('chart.js').then(module => {
      module.Chart.register(module.BarController, module.BarElement, module.CategoryScale,
        module.LinearScale, module.Tooltip);
      return module.Chart;
    }).catch(error => {
      library = null;
      throw error;
    });
  }
  return library;
}

function seriesColor(key, dark) {
  if (key === 'country:unknown') return dark ? '#a1a1aa' : '#71717a';
  let hash = 2166136261;
  for (const char of key) hash = Math.imul(hash ^ char.codePointAt(0), 16777619) >>> 0;
  hash ^= hash >>> 16;
  hash = Math.imul(hash, 0x85ebca6b) >>> 0;
  hash ^= hash >>> 13;
  return `hsl(${(hash >>> 0) % 360} ${dark ? 64 : 60}% ${dark ? 65 : 48}%)`;
}

function wrapLabel(label, width) {
  const lines = [];
  let line = '';
  for (const word of label.split(/\s+/)) {
    if (line && line.length + word.length + 1 > width) {
      lines.push(line);
      line = '';
    }
    let remaining = word;
    while (remaining.length > width) {
      if (line) { lines.push(line); line = ''; }
      lines.push(remaining.slice(0, width));
      remaining = remaining.slice(width);
    }
    line = line ? `${line} ${remaining}` : remaining;
  }
  if (line) lines.push(line);
  return lines;
}

export function orderYearlySegments(datasets, yearCount) {
  const segments = datasets.flatMap(dataset => dataset.data.flatMap((value, year) =>
    value == null || value === 0 ? [] : [{ dataset, value, year }]));

  // A dataset spans only one year, allowing each bar to have its own stack order.
  return segments
    .sort((a, b) => b.value - a.value || a.dataset.key.localeCompare(b.dataset.key) || a.year - b.year)
    .map(({ dataset, value, year }) => ({
      ...dataset,
      data: Array.from({ length: yearCount }, (_, index) => index === year ? value : 0),
    }));
}

const ProfileHistory = {
  mounted() {
    this.disposed = false;
    this.themeObserver = new MutationObserver(() => this.renderChart());
    this.themeObserver.observe(document.documentElement, { attributes: true, attributeFilter: ['class'] });
    this.visibilityObserver = new IntersectionObserver(entries => {
      if (entries.some(entry => entry.isIntersecting)) {
        this.visible = true;
        this.visibilityObserver.disconnect();
        this.renderChart();
      }
    }, { rootMargin: '200px' });
    this.visibilityObserver.observe(this.el);
  },

  updated() { this.renderChart(); },
  reconnected() { this.renderChart(); },

  async renderChart() {
    if (!this.visible || this.disposed) return;
    let Chart;
    try { Chart = await loadChart(); } catch {
      if (!this.disposed) this.el.dataset.chartError = 'true';
      return;
    }
    if (this.disposed) return;
    const canvas = this.el.querySelector('[data-yearly-chart]');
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
    const text = dark ? '#a1a1aa' : '#71717a';
    const format = new Intl.NumberFormat(data.locale, data.money
      ? { style: 'currency', currency: data.currency }
      : { maximumFractionDigits: 0 });
    const axisFormat = new Intl.NumberFormat(data.locale, data.money
      ? { style: 'currency', currency: data.currency, notation: 'compact', maximumFractionDigits: 1 }
      : { maximumFractionDigits: 0 });
    const amount = value => value == null ? data.unavailable_label : format.format(value);
    const yearRotation = width => width / Math.max(data.years.length, 1) < 40 ? 90 : 0;
    const rotation = yearRotation(canvas.parentElement.clientWidth);
    this.chart = new Chart(canvas, {
      type: 'bar',
      data: {
        labels: data.years.map(String),
        datasets: orderYearlySegments(data.datasets, data.years.length).map(dataset => ({
          ...dataset,
          backgroundColor: seriesColor(dataset.key, dark),
          borderWidth: 0,
          maxBarThickness: 44,
          categoryPercentage: 0.8,
          barPercentage: 0.9,
        })),
      },
      options: {
        responsive: true,
        maintainAspectRatio: false,
        animation: false,
        onResize(chart, size) {
          const angle = yearRotation(size.width);
          chart.options.scales.x.ticks.minRotation = angle;
          chart.options.scales.x.ticks.maxRotation = angle;
        },
        interaction: { mode: 'nearest', intersect: true },
        scales: {
          x: {
            stacked: true,
            grid: { display: false },
            border: { display: false },
            ticks: { color: text, autoSkip: false, maxRotation: rotation, minRotation: rotation,
              callback: value => `${data.years[value]}${data.partial[value] ? '*' : ''}`, font: { size: 11 } },
          },
          y: {
            stacked: true,
            beginAtZero: true,
            border: { display: false },
            grid: { color: dark ? '#303034' : '#eeeeef', drawTicks: false },
            title: { display: true, text: data.unit, color: text, font: { size: 11 } },
            ticks: { color: text, precision: 0, maxTicksLimit: 6, padding: 8,
              callback: value => axisFormat.format(value), font: { size: 11 } },
          },
        },
        plugins: {
          legend: { display: false },
          tooltip: {
            backgroundColor: dark ? '#fafafa' : '#18181b',
            titleColor: dark ? '#18181b' : '#fafafa',
            bodyColor: dark ? '#18181b' : '#fafafa',
            footerColor: dark ? '#52525b' : '#d4d4d8',
            padding: 10,
            cornerRadius: 8,
            bodyFont: { size: 12 },
            filter: context => context.parsed.y !== 0,
            callbacks: {
              label: context => {
                const width = Math.max(12, Math.min(42, Math.floor(canvas.clientWidth / 7) - 6));
                const formattedAmount = amount(context.parsed.y);
                const labelWidth = data.money ? width : Math.max(4, width - formattedAmount.length - 2);
                const lines = wrapLabel(context.dataset.label, labelWidth);
                if (data.money) lines.push(formattedAmount);
                else lines[lines.length - 1] += `: ${formattedAmount}`;
                if (context.dataset.partial[context.dataIndex]) lines.push(data.partial_label);
                return lines;
              },
              footer: contexts => {
                if (!contexts.length) return '';
                const index = contexts[0].dataIndex;
                const lines = [`${data.total_label}: ${amount(data.totals[index])}`];
                if (data.partial[index] && !contexts.some(context => context.dataset.partial[index])) {
                  lines.push(data.partial_label);
                }
                return lines;
              },
            },
          },
        },
      },
    });
    canvas.dataset.chartReady = 'true';
    delete this.el.dataset.chartError;
  },

  destroyed() {
    this.disposed = true;
    this.visibilityObserver.disconnect();
    this.themeObserver.disconnect();
    this.chart?.destroy();
  },
};

export default { ProfileHistory };
