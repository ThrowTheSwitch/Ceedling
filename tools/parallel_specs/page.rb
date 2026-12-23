# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

module ParallelSpecs

  # Shows a report as Markdown, for the console and for GitHub's page about the run
  module Page

    module_function

    def render(report)
      metrics = report.metrics
      return [
        "### Parallel #{metrics['suite']} specs: #{report.pass? ? 'passed' : 'failed'}\n",
        "#{report.summary_line} #{timing( metrics )}\n",
        bullets( report.problems + report.failed ),
        table( %w[Worker Seconds Examples], metrics['workers'] ),
        table( %w[Slowest Seconds], metrics['slowest'] )
      ].reject( &:empty? ).join( "\n" )
    end

    def timing(metrics)
      return "in #{metrics['wall']} s, for #{metrics['work']} s of work. Balance #{metrics['balance'] || 'unknown'}."
    end

    def bullets(lines)
      return lines.map { |line| "- **#{line}**\n" }.join
    end

    def table(titles, rows)
      return '' if rows.empty?

      return [titles, titles.map { '---' }, *rows.map( &:values )].map { |cells| "| #{cells.join( ' | ' )} |\n" }.join
    end

  end

end
