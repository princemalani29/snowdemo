"""
build_intro_pptx.py

Python script to generate intro.pptx from the markdown content in intro.slides.md.
Requires: python-pptx (pip install python-pptx)

This script creates slides with titles, bullet points, and speaker notes. It also builds a simple, editable Medallion Architecture diagram using native shapes.
"""
from pptx import Presentation
from pptx.util import Inches, Pt
from pptx.enum.shapes import MSO_AUTO_SHAPE
from pptx.dml.color import RGBColor

import textwrap

# Configuration
INPUT_MD = 'deck/intro.slides.md'
OUTPUT_PPTX = 'intro.pptx'
TITLE_FONT_SIZE = Pt(28)
BODY_FONT_SIZE = Pt(18)
NOTE_FONT_SIZE = Pt(12)

prs = Presentation()
# Use blank slide layout for full control
blank_slide_layout = prs.slide_layouts[6]

# Basic helper to add a title + bullets slide
def add_bullets_slide(title, bullets, notes=None):
    slide = prs.slides.add_slide(blank_slide_layout)
    # title
    title_box = slide.shapes.add_textbox(Inches(0.5), Inches(0.2), Inches(9), Inches(1))
    tf = title_box.text_frame
    p = tf.paragraphs[0]
    p.text = title
    p.font.size = TITLE_FONT_SIZE
    p.font.bold = True

    # body box
    body_box = slide.shapes.add_textbox(Inches(0.5), Inches(1.5), Inches(9), Inches(4.5))
    btf = body_box.text_frame
    btf.word_wrap = True
    for i, b in enumerate(bullets):
        p = btf.add_paragraph() if i>0 else btf.paragraphs[0]
        p.text = b
        p.level = 0
        p.font.size = BODY_FONT_SIZE

    if notes:
        slide.notes_slide.notes_text_frame.text = notes

    return slide

# Function to add medallion architecture diagram slide
def add_medallion_slide():
    title = 'Medallion Architecture — Reference Diagram'
    slide = prs.slides.add_slide(blank_slide_layout)
    title_box = slide.shapes.add_textbox(Inches(0.5), Inches(0.2), Inches(9), Inches(0.8))
    title_box.text_frame.text = title
    title_box.text_frame.paragraphs[0].font.size = TITLE_FONT_SIZE
    title_box.text_frame.paragraphs[0].font.bold = True

    # Left: Data sources
    left_x = Inches(0.3)
    left_y = Inches(1.2)
    box_w = Inches(2)
    box_h = Inches(0.5)
    sources = ['CRM', 'Web / Mobile events', 'Billing', 'Support', 'External data']
    for i, s in enumerate(sources):
        y = left_y + i * (box_h + Inches(0.08))
        shp = slide.shapes.add_shape(MSO_AUTO_SHAPE.ROUNDED_RECTANGLE, left_x, y, box_w, box_h)
        shp.fill.solid()
        shp.fill.fore_color.rgb = RGBColor(240,240,240)
        shp.line.color.rgb = RGBColor(100,100,100)
        shp.text_frame.text = s

    # Ingestion box
    ing_x = Inches(2.8)
    ing_y = Inches(1.6)
    ing_w = Inches(1.8)
    ing_h = Inches(1.0)
    ing = slide.shapes.add_shape(MSO_AUTO_SHAPE.ROUNDED_RECTANGLE, ing_x, ing_y, ing_w, ing_h)
    ing.fill.solid()
    ing.fill.fore_color.rgb = RGBColor(230,230,250)
    ing.text_frame.text = 'Ingest: Batch & Streaming\n(Kafka/Event Hubs, S3/ADLS)'

    # Medallion stack (Bronze, Silver, Gold)
    center_x = Inches(5.0)
    bronze_y = Inches(1.0)
    layer_w = Inches(3.0)
    layer_h = Inches(0.7)

    bronze = slide.shapes.add_shape(MSO_AUTO_SHAPE.RECTANGLE, center_x, bronze_y + 2*layer_h, layer_w, layer_h)
    bronze.fill.solid()
    bronze.fill.fore_color.rgb = RGBColor(200,200,200)
    bronze.text_frame.text = 'Bronze — Raw events & snapshots\nDelta Lake (immutable)'

    silver = slide.shapes.add_shape(MSO_AUTO_SHAPE.RECTANGLE, center_x, bronze_y + layer_h, layer_w, layer_h)
    silver.fill.solid()
    silver.fill.fore_color.rgb = RGBColor(220,220,220)
    silver.text_frame.text = 'Silver — Cleansed & Conformed\ndedup | enrich | canonical IDs'

    gold = slide.shapes.add_shape(MSO_AUTO_SHAPE.RECTANGLE, center_x, bronze_y, layer_w, layer_h)
    gold.fill.solid()
    gold.fill.fore_color.rgb = RGBColor(255,140,0)  # databricks orange
    gold.text_frame.text = 'Gold — Curated + aggregates\nCustomer Profile | BI & Features'

    # Consumers on the right
    cons_x = Inches(8.3)
    cons_y = Inches(1.2)
    consumers = ['BI Dashboards (Power BI / Tableau)', 'Operational APIs / Apps', 'Data Science & ML (Notebooks → MLflow)']
    for i, c in enumerate(consumers):
        y = cons_y + i * (box_h + Inches(0.08))
        shp = slide.shapes.add_shape(MSO_AUTO_SHAPE.ROUNDED_RECTANGLE, cons_x, y, box_w + Inches(0.6), box_h)
        shp.fill.solid()
        shp.fill.fore_color.rgb = RGBColor(240,240,240)
        shp.text_frame.text = c

    # Platform services band below
    band_y = Inches(3.2)
    band = slide.shapes.add_shape(MSO_AUTO_SHAPE.ROUNDED_RECTANGLE, Inches(0.5), band_y, Inches(10), Inches(0.6))
    band.fill.solid()
    band.fill.fore_color.rgb = RGBColor(245,245,245)
    band.text_frame.text = 'Platform services: Delta Lake | Delta Live Tables | Unity Catalog | Jobs | Autoscaling Compute | MLflow'

    # Notes for presenter
    note_text = (
        'Diagram shows data flowing from sources → ingest → medallion layers (bronze→silver→gold) → consumers.\n'
        'Platform services (Delta, DLT, Unity Catalog, MLflow) provide governance, orchestration, and model lifecycle.\n'
        'Call out ACID, time travel, and feature store/serving near gold and MLflow.'
    )
    slide.notes_slide.notes_text_frame.text = note_text

    return slide

# Parse the markdown file and create slides. We'll split by lines and detect slide headings.
with open(INPUT_MD, 'r', encoding='utf-8') as f:
    md = f.read()

# Simple split by 'Slide' headings in the md file
sections = md.split('\n\nSlide ')
# The first chunk may be header; keep parsing for Slide n — Title
for sec in sections:
    sec = sec.strip()
    if not sec:
        continue
    if sec.startswith('1 —') or sec.startswith('1 —') or sec.startswith('1'): # handle first
        # fallback: just add a title slide
        add_bullets_slide('Databricks — Unlocking the Lakehouse for Enterprise AI', ['Prince Malani, Principal Solutions Architect, Databricks'], 'Intro slide')
    # we won't overcomplicate parsing; instead build slides programmatically for key parts

# Build a sequence of slides matching the earlier plan
slides_data = [
    ('Databricks — Unlocking the Lakehouse for Enterprise AI', ['Executive overview & Customer 360 reference architecture', 'Prince Malani, Principal Solutions Architect, Databricks'], 'Welcome — quick executive line on value.'),
    ('Executive Summary', ['Databricks unifies data engineering, analytics, and ML on a Lakehouse', 'Outcome: faster insights, consolidated spend, improved compliance, higher ML velocity', 'Proposed next step: 4-week Customer 360 POC'], 'Top-line benefits for execs.'),
    ('Why the Lakehouse matters', ['Breaks tool sprawl', 'Reduces time to decision', 'Lowers risk via ACID + governance'], 'Translate technology into business outcomes.'),
    ('Agenda', ['Business value & ROI', 'High-level platform & medallion architecture', 'Customer 360 reference architecture', 'Cost & operational model', 'POC proposal and success criteria', 'Q&A / next steps'], ''),
    ('Databricks platform', ['Delta Lake, managed compute, collaborative workspace, MLflow & Model Registry, Unity Catalog'], ''),
    ('Business capabilities & executive KPIs', ['Faster time to insight', 'Cost containment', 'Revenue enablement via personalization', 'Risk & compliance'], ''),
    ('ROI themes — Customer 360 lens', ['Single customer view across CRM, web, billing, support', 'Outcomes: better conversions, reduced churn, faster resolution'], ''),
    ('Customer 360 use case', ['Problem: fragmented data; inconsistent identifiers', 'Approach: ingest → medallion (bronze→silver→gold) → unify entity & features', 'Impact: single source of truth, real-time personalization, executive dashboards'], ''),
]

for t,b,n in slides_data:
    add_bullets_slide(t, b, n)

# Add medallion diagram slide
add_medallion_slide()

# Add remaining slides programmatically
remaining = [
    ('Architecture callouts for C-suite', ['Unity Catalog centralizes policies & lineage', 'Scalability & cost control via autoscaling + spot nodes', 'Risk mitigation: ACID, audit logs, immutable raw layer'], ''),
    ('Security & Compliance', ['Centralized access control with Unity Catalog & cloud IAM', 'Encryption in transit & at rest; auditing & logging', 'Include security and legal in POC kickoff'], ''),
    ('Cost & Operational Model', ['Licensing + consumption model; compute sizing & autoscaling are key levers', 'Best practices: ephemeral clusters, caching, centralized job orchestration', 'Track cost-per-query and active cluster hours'], ''),
    ('Customer 360 — architecture to value', ['Consolidate sources into Bronze', 'Identity resolution in Silver', 'Unified customer profile in Gold; produce propensity, CLV, churn scores'], ''),
    ('POC proposal (4 weeks)', ['Week 0: kickoff & access', 'Week 1-2: ingest & medallion layers', 'Week 3: dashboard & model', 'Week 4: validation & handoff'], ''),
    ('Risks & mitigation', ['Data quality: start small & tests', 'Access & compliance: Unity Catalog & least privilege', 'Cost: cluster policies & budget alerts'], ''),
    ('Example KPIs & Executive dashboard', ['KPIs: CLV, Churn Rate, Net Revenue Retention', 'Dashboard layout: top-line KPIs, cohort trends, model-driven segments'], ''),
    ('Next steps & CTA', ['Approve 4-week POC', 'Identify sponsor & stakeholders', 'Grant data access'], 'Contact: Prince Malani — Principal Solutions Architect, Databricks'),
    ('Appendix: Technical reference & integrations', ['Delta Live Tables, MLflow, Databricks Jobs, Unity Catalog, Photon / Serverless'], ''),
    ('Appendix: Example data model & feature store', ['Entities: customer, transactions, sessions, support tickets', 'Example features: recency, frequency, avg order value, churn risk'], ''),
    ('Thank you', ['Prince Malani, Principal Solutions Architect, Databricks', 'Email: [placeholder]'], ''),
]

for t,b,n in remaining:
    add_bullets_slide(t, b, n)

# Save the presentation
prs.save(OUTPUT_PPTX)
print(f'Saved {OUTPUT_PPTX}')
