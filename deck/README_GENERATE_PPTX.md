# Generate the PPTX (README)

This folder contains the slide content and a Python script to generate the PPTX file locally.

Files:
- intro.slides.md — Full slide content and speaker notes in markdown.
- build_intro_pptx.py — Python script that builds intro.pptx using python-pptx.

How to generate intro.pptx locally
1. Ensure you have Python 3.8+ installed.
2. Create a virtual environment (optional but recommended):
   python -m venv venv
   source venv/bin/activate   # macOS / Linux
   venv\Scripts\activate    # Windows PowerShell
3. Install dependency:
   pip install python-pptx
4. Run the generator script from repo root:
   python deck/build_intro_pptx.py
5. The script will create intro.pptx in the repo root.

Notes & next steps
- The generated PPTX contains editable shapes and speaker notes. The medallion architecture is built using native PPT shapes so it's editable in PowerPoint.
- If you want me to push a ready-made binary PPTX into the repo instead, I can do that via a base64 block pasted here (you can decode) or upload to a hosting URL you provide. The generator script is the recommended, reproducible approach.
