import json
import re
from pathlib import Path
from apex_arena._types import GradingResult

# --- INTERNAL VALIDATION ENGINE (Your Ground Truth) ---
# This must perfectly implement the rules described in task.yaml

def get_ground_truth(data):
    """
    Computes the perfect validation_results.json based on the input data.
    You will implement your 'from scratch' logic here.
    """
    # [Internal logic: Validate documents against schemas]
    # For the sake of the grader, this function should return the 
    # EXACT dictionary structure expected in validation_results.json.
    pass 

# --- GRADING LOGIC ---

def grade(task_input: str) -> GradingResult:
    # 1. Load Data Securely
    DATA_FILE_TESTS = Path("/tests/validation_request.json")
    DATA_FILE_WORKDIR = Path("/workdir/data/validation_request.json")
    
    input_data = None
    for path in [DATA_FILE_TESTS, DATA_FILE_WORKDIR]:
        if path.exists():
            input_data = json.loads(path.read_text())
            break
            
    if not input_data:
        return GradingResult(score=0.0, feedback="Critical Error: Input data not found.")

    # 2. Compute Expected Results
    expected = get_ground_truth(input_data)

    # 3. Load Agent Output
    agent_output_path = Path("/workdir/validation_results.json")
    if not agent_output_path.exists():
        return GradingResult(score=0.0, feedback="Output file 'validation_results.json' missing.")

    try:
        agent_results = json.loads(agent_output_path.read_text())
    except json.JSONDecodeError:
        return GradingResult(score=0.0, feedback="Output file contains invalid JSON.")

    # 4. Compare Results
    # Check Summary first (Quick fail)
    if agent_results.get("summary") != expected.get("summary"):
        return GradingResult(
            score=0.0, 
            feedback=f"Summary stats mismatch. Expected {expected['summary']}, got {agent_results.get('summary')}"
        )

    # Check Document Validity
    for exp_res, agt_res in zip(expected["validation_results"], agent_results["validation_results"]):
        if exp_res["valid"] != agt_res["valid"]:
            return GradingResult(score=0.0, feedback=f"Document {exp_res['document_id']} validity is incorrect.")
        
        # Check Error Details (counts and types)
        if len(exp_res["errors"]) != len(agt_res["errors"]):
             return GradingResult(score=0.0, feedback=f"Error count mismatch for {exp_res['document_id']}.")

    return GradingResult(
        score=1.0, 
        subscores={"validation": 1.0},
        weights={"validation": 1.0},
        feedback="All documents validated correctly. Summary stats match perfectly."
    )