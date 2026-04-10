import tkinter as tk
from tkinter import ttk, messagebox
import os
import threading
import time

# Import your existing backend modules
from mano_computer import Computer
from control_unit import ControlUnit
from profiler import Profiler, load_files_into_memory
from assembler import assemble_program

class ManoGUI(tk.Tk):
    def __init__(self, computer, control_unit, profiler):
        super().__init__()

        self.computer = computer
        self.control_unit = control_unit
        self.profiler = profiler
        
        self.title("Mano Basic Computer Simulator - GUI Bonus")
        self.geometry("1000x700")
        self.resizable(False, False)

        # State tracking
        self.is_running_fast = False
        self.shapes = {} # To store canvas item IDs for registers
        self.texts = {}  # To store canvas text IDs
        self.values = {} # To store current register values for tooltips

        # --- LAYOUT SETUP ---
        self._setup_ui()
        self._draw_datapath()
        self._update_display(init=True)

    def _setup_ui(self):
        """Creates the main layout: Toolbar, Canvas, and Info Panel."""
        
        # 1. Top Toolbar (Controls)
        toolbar = tk.Frame(self, bd=1, relief=tk.RAISED)
        toolbar.pack(side=tk.TOP, fill=tk.X)

        tk.Button(toolbar, text="Next Cycle (Step)", command=self.step_cycle, bg="#e1f5fe").pack(side=tk.LEFT, padx=5, pady=5)
        tk.Button(toolbar, text="Next Instruction", command=self.step_instruction, bg="#b3e5fc").pack(side=tk.LEFT, padx=5, pady=5)
        
        self.btn_run = tk.Button(toolbar, text="Fast Forward / Run", command=self.toggle_run, bg="#81d4fa")
        self.btn_run.pack(side=tk.LEFT, padx=5, pady=5)

        tk.Button(toolbar, text="Reset", command=self.reset_simulation, bg="#ffcdd2").pack(side=tk.RIGHT, padx=5, pady=5)

        # 2. Main Canvas (The Datapath Visualization)
        self.canvas = tk.Canvas(self, bg="white", width=700, height=600)
        self.canvas.pack(side=tk.LEFT, fill=tk.BOTH, expand=True)
        
        # Bind Mouse Motion for Tooltips
        self.canvas.bind("<Motion>", self._on_mouse_hover)

        # 3. Right Sidebar (Info & Profiler)
        sidebar = tk.Frame(self, width=280, bg="#f0f0f0", bd=2, relief=tk.SUNKEN)
        sidebar.pack(side=tk.RIGHT, fill=tk.Y)
        sidebar.pack_propagate(False) # Prevent shrinking

        # Status Labels
        tk.Label(sidebar, text="System Status", font=("Arial", 12, "bold"), bg="#f0f0f0").pack(pady=(10, 5))
        
        self.lbl_micro_op = tk.Label(sidebar, text="T0: Start", bg="white", fg="blue", wraplength=260, relief=tk.RIDGE, padx=5, pady=5)
        self.lbl_micro_op.pack(fill=tk.X, padx=10)

        self.lbl_instruction = tk.Label(sidebar, text="IR: 0000", bg="#f0f0f0")
        self.lbl_instruction.pack(pady=5)

        # Profiler Section
        tk.Label(sidebar, text="Profiler Metrics", font=("Arial", 12, "bold"), bg="#f0f0f0").pack(pady=(20, 5))
        
        self.lbl_cycles = tk.Label(sidebar, text="Total Cycles: 0", anchor="w", bg="#f0f0f0")
        self.lbl_cycles.pack(fill=tk.X, padx=20)
        
        self.lbl_inst_count = tk.Label(sidebar, text="Instructions: 0", anchor="w", bg="#f0f0f0")
        self.lbl_inst_count.pack(fill=tk.X, padx=20)
        
        self.lbl_cpi = tk.Label(sidebar, text="CPI: 0.00", anchor="w", bg="#f0f0f0")
        self.lbl_cpi.pack(fill=tk.X, padx=20)

        self.lbl_mem_bw = tk.Label(sidebar, text="Mem Bandwidth: 0", anchor="w", bg="#f0f0f0")
        self.lbl_mem_bw.pack(fill=tk.X, padx=20)

        # Tooltip Label (Bottom of sidebar)
        tk.Label(sidebar, text="Hover Info:", font=("Arial", 10, "bold"), bg="#f0f0f0").pack(side=tk.BOTTOM, pady=(0, 5))
        self.lbl_tooltip = tk.Label(sidebar, text="Hover over a register...", bg="#fff9c4", height=3, relief=tk.GROOVE)
        self.lbl_tooltip.pack(side=tk.BOTTOM, fill=tk.X, padx=10, pady=10)


    def _draw_datapath(self):
        """Draws the static architecture: Bus, Memory, and Registers."""
        c = self.canvas
        
        # Dimensions
        cw, ch = 700, 600
        bus_x = 350
        reg_w, reg_h = 80, 40
        
        # 1. The Common Bus (Vertical)
        c.create_line(bus_x, 50, bus_x, 550, width=8, fill="#555", tags="BUS")
        c.create_text(bus_x, 30, text="COMMON BUS", font=("Arial", 10, "bold"))

        # 2. Memory Unit (Top Center)
        self._draw_component("MEM", bus_x - 60, 60, 120, 80, "MEMORY\n4096 x 16")

        # 3. Registers Layout
        # Left Side: AR, PC
        self._draw_register("PC", bus_x - 150, 200, reg_w, reg_h)
        self._draw_register("AR", bus_x - 150, 300, reg_w, reg_h)
        
        # Right Side: DR, AC, IR, TR
        self._draw_register("IR", bus_x + 70, 200, reg_w, reg_h)
        self._draw_register("TR", bus_x + 70, 300, reg_w, reg_h)
        self._draw_register("DR", bus_x + 70, 400, reg_w, reg_h)
        self._draw_register("AC", bus_x + 70, 500, reg_w, reg_h)

        # 1-bit Registers (E, I, SC) - Visualized simply near the bottom or top
        self._draw_register("E", bus_x + 160, 500, 30, 40) # Next to AC
        self._draw_register("SC", bus_x - 200, 500, 40, 40)

        # ALU (Below DR/AC connection usually, but we place it conceptually)
        c.create_polygon(bus_x, 480, bus_x+40, 550, bus_x-40, 550, fill="#ddd", outline="black")
        c.create_text(bus_x, 530, text="ALU")


    def _draw_register(self, name, x, y, w, h):
        """Helper to draw a register box and store its ID."""
        # Draw Box
        rect_id = self.canvas.create_rectangle(x, y, x+w, y+h, fill="white", outline="black", width=2, tags=f"REG_{name}")
        
        # Draw Label (Name)
        self.canvas.create_text(x + w/2, y - 10, text=name, font=("Arial", 9, "bold"))
        
        # Draw Value Text (Inside)
        text_id = self.canvas.create_text(x + w/2, y + h/2, text="0000", font=("Courier", 10))
        
        # Draw connection line to Bus
        bus_x = 350
        if x < bus_x: # Left side
            self.canvas.create_line(x+w, y+h/2, bus_x, y+h/2, fill="#999", width=2)
        else: # Right side
            self.canvas.create_line(x, y+h/2, bus_x, y+h/2, fill="#999", width=2)

        # Store IDs for updates
        self.shapes[name] = rect_id
        self.texts[name] = text_id
        
        # Store coordinates for hover detection [x1, y1, x2, y2]
        self.values[name] = {'val': 0, 'coords': (x, y, x+w, y+h)}

    def _draw_component(self, name, x, y, w, h, label):
        """Helper for Memory unit."""
        rect_id = self.canvas.create_rectangle(x, y, x+w, y+h, fill="#e0e0e0", outline="black", width=2)
        self.canvas.create_text(x + w/2, y + h/2, text=label, font=("Arial", 10))
        self.shapes[name] = rect_id
        # Memory value tracking is complex, we just track coords for hover
        self.values[name] = {'val': "Block", 'coords': (x, y, x+w, y+h)}

    # --- LOGIC INTEGRATION ---

    def step_cycle(self):
        """Executes one clock cycle."""
        result = self.control_unit.next_cycle()
        self._process_result(result)
        self._update_display(result.get('changed', []))
        return result['halted']

    def step_instruction(self):
        """Executes until SC=0."""
        # Execute first cycle
        halted = self.step_cycle()
        if halted: return

        # Loop until SC resets to 0
        while self.computer.get_register('SC') != 0:
            halted = self.step_cycle()
            # Add a tiny delay if running step-inst so user sees the flow briefly? 
            # No, standard step_inst usually jumps. We will refresh GUI at the end.
            if halted: break

    def toggle_run(self):
        """Handles Fast Forward / Run."""
        if not self.is_running_fast:
            self.is_running_fast = True
            self.btn_run.config(text="Stop", bg="#ef9a9a")
            # Run in a separate thread to not freeze GUI
            threading.Thread(target=self._run_loop, daemon=True).start()
        else:
            self.is_running_fast = False
            self.btn_run.config(text="Fast Forward / Run", bg="#81d4fa")

    def _run_loop(self):
        """Threaded loop for running."""
        while self.is_running_fast:
            halted = self.step_cycle()
            time.sleep(0.05) # Speed control (adjust for "Fast")
            if halted:
                self.is_running_fast = False
                self.btn_run.config(text="Fast Forward / Run", bg="#81d4fa")
                messagebox.showinfo("Simulation", "Program Halted (HLT).")
                break

    def reset_simulation(self):
        """Resets the computer."""
        self.is_running_fast = False
        self.btn_run.config(text="Fast Forward / Run", bg="#81d4fa")
        self.computer.reset()
        self.control_unit.halted = False
        self.profiler.reset()
        self.computer.set_register('PC', 0x100) # Reset PC to start
        self._update_display(init=True)
        self.lbl_micro_op.config(text="System Reset")

    def _process_result(self, result):
        """Updates Labels based on cycle result."""
        self.lbl_micro_op.config(text=result['micro_operation'])
        self.lbl_instruction.config(text=f"Current IR: 0x{result['instruction']:04X}")

    def _update_display(self, changed_components=None, init=False):
        """Updates the Canvas text and handles Flashing."""
        if changed_components is None: changed_components = []

        # Update all Register texts
        for reg in ['AR', 'PC', 'DR', 'AC', 'IR', 'TR', 'E', 'SC']:
            val = self.computer.get_register(reg)
            
            # Update internal tracking for hover
            self.values[reg]['val'] = val

            # Format text
            if reg in ['AR', 'PC']:
                txt = f"{val:03X}"
            elif reg in ['E']:
                txt = f"{val}"
            else:
                txt = f"{val:04X}"
            
            # Update Canvas Text
            if reg in self.texts:
                self.canvas.itemconfigure(self.texts[reg], text=txt)

            # Handle Flash Animation 
            if reg in changed_components:
                self._flash_component(reg)

        if "M" in str(changed_components): # If memory changed
             self._flash_component("MEM")

        # Update Profiler Labels [cite: 60]
        metrics = self.profiler.get_metrics()
        self.lbl_cycles.config(text=f"Total Cycles: {metrics['Total_Cycles']}")
        self.lbl_inst_count.config(text=f"Instructions: {metrics['Instructions_Executed']}")
        
        cpi = metrics['Total_Cycles'] / metrics['Instructions_Executed'] if metrics['Instructions_Executed'] > 0 else 0
        self.lbl_cpi.config(text=f"CPI: {cpi:.2f}")
        
        bw = metrics['Memory_Reads'] + metrics['Memory_Writes']
        self.lbl_mem_bw.config(text=f"Mem Bandwidth: {bw}")

    def _flash_component(self, name):
        """Changes color to yellow, then back to white."""
        if name in self.shapes:
            # Set highlight color
            self.canvas.itemconfigure(self.shapes[name], fill="#fff59d") # Yellowish
            # Schedule revert
            self.after(300, lambda: self.canvas.itemconfigure(self.shapes[name], fill="white" if name != "MEM" else "#e0e0e0"))

    def _on_mouse_hover(self, event):
        """Checks if mouse is over a register and updates tooltip."""
        x, y = event.x, event.y
        found = False
        
        for name, data in self.values.items():
            x1, y1, x2, y2 = data['coords']
            if x1 <= x <= x2 and y1 <= y <= y2:
                val = data['val']
                if isinstance(val, int):
                    # Show Hex and Signed Decimal
                    signed_val = val if val < 0x8000 else val - 0x10000
                    self.lbl_tooltip.config(text=f"{name}\nHex: 0x{val:X}\nDecimal: {signed_val}")
                else:
                    self.lbl_tooltip.config(text=f"{name}\n{val}")
                found = True
                break
        
        if not found:
            self.lbl_tooltip.config(text="Hover over a register...")

# --- MAIN LAUNCHER ---
if __name__ == "__main__":
    # Initialize Core Components
    profiler = Profiler()
    computer = Computer(profiler)
    control_unit = ControlUnit(computer, profiler)

    # 1. Load Files (Same logic as main.py)
    ASSEMBLY_FILE = "program.asm"
    HEX_FILE = "program.txt"

    if os.path.exists(ASSEMBLY_FILE):
        print(f"Assembly file found. Assembling...")
        assemble_program(ASSEMBLY_FILE, HEX_FILE)
    
    try:
        load_files_into_memory(computer, HEX_FILE, "data.txt")
    except Exception as e:
        print(f"Error loading files: {e}")

    computer.set_register('PC', 0x100)
    profiler.reset()

    # 2. Start GUI
    app = ManoGUI(computer, control_unit, profiler)
    app.mainloop()
