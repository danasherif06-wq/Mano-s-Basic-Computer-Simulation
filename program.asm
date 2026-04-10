import tkinter as tk
from tkinter import ttk, messagebox, font
import os
import threading
import time

# Import your existing backend modules
from mano_computer import Computer
from control_unit import ControlUnit
from profiler import Profiler, load_files_into_memory
from assembler import assemble_program

# --- THEME CONFIGURATION ---
THEME = {
    "bg_main": "#1e1e1e",       # Dark Grey
    "bg_canvas": "#262626",     # Slightly lighter grey
    "bus_color": "#00bcd4",     # Neon Cyan
    "reg_border": "#00e676",    # Neon Green
    "reg_fill": "#333333",      # Dark Box
    "text_main": "#ffffff",     # White
    "text_accent": "#00e676",   # Green Text
    "flash_color": "#ffeb3b",   # Bright Yellow/White for updates
    "btn_step": "#5c6bc0",      # Indigo
    "btn_inst": "#26a69a",      # Teal
    "btn_run": "#ffa726",       # Orange
    "btn_reset": "#ef5350",     # Red
}

class ManoGUI(tk.Tk):
    def __init__(self, computer, control_unit, profiler, hex_file, data_file):
        super().__init__()

        self.computer = computer
        self.control_unit = control_unit
        self.profiler = profiler
        
        # Store file names so we can reload them on reset
        self.hex_file = hex_file
        self.data_file = data_file
        
        self.title("MANO SIMULATOR [CYBER_EDITION]")
        self.geometry("1100x750")
        self.configure(bg=THEME["bg_main"])
        self.resizable(False, False)

        # Custom Fonts
        self.font_header = font.Font(family="Consolas", size=14, weight="bold")
        self.font_reg = font.Font(family="Consolas", size=10)
        self.font_val = font.Font(family="Consolas", size=12, weight="bold")
        self.font_mono = font.Font(family="Consolas", size=10)

        # State tracking
        self.is_running_fast = False
        self.shapes = {} 
        self.texts = {}  
        self.values = {} 

        self._setup_ui()
        self._draw_datapath()
        self._update_display(init=True)

    def _setup_ui(self):
        """Creates the main layout."""
        
        # 1. Header / Toolbar
        header_frame = tk.Frame(self, bg=THEME["bg_main"], pady=10)
        header_frame.pack(side=tk.TOP, fill=tk.X)
        
        title = tk.Label(header_frame, text="MANO BASIC COMPUTER // SYSTEM MONITOR", 
                         bg=THEME["bg_main"], fg=THEME["bus_color"], font=self.font_header)
        title.pack(side=tk.TOP, pady=(0, 10))

        # Buttons Container
        btn_frame = tk.Frame(header_frame, bg=THEME["bg_main"])
        btn_frame.pack()

        # Helper to make styled buttons
        def make_btn(parent, text, cmd, color):
            return tk.Button(parent, text=text, command=cmd, bg=color, fg="white", 
                             font=("Segoe UI", 9, "bold"), relief="flat", padx=15, pady=5, 
                             activebackground="white", activeforeground=color)

        make_btn(btn_frame, "► NEXT CYCLE", self.step_cycle, THEME["btn_step"]).pack(side=tk.LEFT, padx=5)
        make_btn(btn_frame, "►► NEXT INSTRUCTION", self.step_instruction, THEME["btn_inst"]).pack(side=tk.LEFT, padx=5)
        
        self.btn_run = make_btn(btn_frame, "⚡ FAST RUN", self.toggle_run, THEME["btn_run"])
        self.btn_run.pack(side=tk.LEFT, padx=5)
        
        make_btn(btn_frame, "↺ SYSTEM RESET", self.reset_simulation, THEME["btn_reset"]).pack(side=tk.LEFT, padx=20)

        # 2. Main Canvas (Center)
        self.canvas = tk.Canvas(self, bg=THEME["bg_canvas"], width=750, height=600, highlightthickness=0)
        self.canvas.pack(side=tk.LEFT, fill=tk.BOTH, expand=True, padx=10, pady=10)
        self.canvas.bind("<Motion>", self._on_mouse_hover)

        # 3. Sidebar (Right) - The "Terminal"
        sidebar = tk.Frame(self, width=300, bg="#121212", bd=0)
        sidebar.pack(side=tk.RIGHT, fill=tk.Y)
        sidebar.pack_propagate(False)

        # Status Console
        tk.Label(sidebar, text="> SYSTEM_LOG", bg="#121212", fg="#757575", font=self.font_mono, anchor="w").pack(fill=tk.X, padx=10, pady=(20, 5))
        
        self.lbl_micro_op = tk.Label(sidebar, text="Waiting...", bg="black", fg=THEME["flash_color"], 
                                     font=("Consolas", 10), wraplength=280, justify="left", 
                                     relief="flat", pady=10, padx=10, borderwidth=1)
        self.lbl_micro_op.pack(fill=tk.X, padx=10)

        self.lbl_instruction = tk.Label(sidebar, text="IR: 0000", bg="#121212", fg="white", font=self.font_mono)
        self.lbl_instruction.pack(pady=5)

        # Divider
        tk.Frame(sidebar, height=1, bg="#333").pack(fill=tk.X, pady=20)

        # Profiler
        tk.Label(sidebar, text="> PERFORMANCE_METRICS", bg="#121212", fg="#757575", font=self.font_mono, anchor="w").pack(fill=tk.X, padx=10, pady=5)
        
        self.lbl_cycles = tk.Label(sidebar, text="CYCLES: 0", bg="#121212", fg="white", font=self.font_mono, anchor="w")
        self.lbl_cycles.pack(fill=tk.X, padx=20)
        
        self.lbl_inst_count = tk.Label(sidebar, text="INSTRUCTIONS: 0", bg="#121212", fg="white", font=self.font_mono, anchor="w")
        self.lbl_inst_count.pack(fill=tk.X, padx=20)
        
        self.lbl_cpi = tk.Label(sidebar, text="CPI: 0.00", bg="#121212", fg="white", font=self.font_mono, anchor="w")
        self.lbl_cpi.pack(fill=tk.X, padx=20)

        self.lbl_mem_bw = tk.Label(sidebar, text="BANDWIDTH: 0", bg="#121212", fg="white", font=self.font_mono, anchor="w")
        self.lbl_mem_bw.pack(fill=tk.X, padx=20)

        # Divider
        tk.Frame(sidebar, height=1, bg="#333").pack(fill=tk.X, pady=20)

        # Hover Info
        tk.Label(sidebar, text="> DATA_INSPECTOR", bg="#121212", fg="#757575", font=self.font_mono, anchor="w").pack(fill=tk.X, padx=10, pady=5)
        self.lbl_tooltip = tk.Label(sidebar, text="HOVER OVER A COMPONENT...", bg="#212121", fg=THEME["bus_color"], 
                                    height=4, font=self.font_mono, justify="center")
        self.lbl_tooltip.pack(side=tk.TOP, fill=tk.X, padx=10, pady=10)


    def _draw_datapath(self):
        """Draws the architecture."""
        c = self.canvas
        cw, ch = 750, 600
        mid_x = 375
        
        # 1. The Common Bus (Glowing Effect)
        # Draw a wider, darker line behind for shadow
        c.create_line(mid_x, 40, mid_x, 560, width=14, fill="#006064", tags="BUS_SHADOW")
        # Draw the main neon line
        c.create_line(mid_x, 40, mid_x, 560, width=6, fill=THEME["bus_color"], tags="BUS")
        
        # Bus Text
        c.create_text(mid_x, 25, text="16-BIT COMMON BUS", fill=THEME["bus_color"], font=("Arial", 8, "bold"))

        # 2. Memory Unit (Top)
        self._draw_component("MEM", mid_x - 80, 60, 160, 90, "MAIN MEMORY\n4096 x 16")

        # 3. Registers
        reg_w, reg_h = 100, 50
        col_left = mid_x - 180
        col_right = mid_x + 80
        
        # Left Column
        self._draw_register("PC", col_left, 200, reg_w, reg_h)
        self._draw_register("AR", col_left, 300, reg_w, reg_h)
        self._draw_register("SC", col_left - 40, 500, 50, 40) # Smaller SC

        # Right Column
        self._draw_register("IR", col_right, 200, reg_w, reg_h)
        self._draw_register("TR", col_right, 300, reg_w, reg_h)
        self._draw_register("DR", col_right, 400, reg_w, reg_h)
        self._draw_register("AC", col_right, 500, reg_w, reg_h)
        
        # Single Bit (E)
        self._draw_register("E", col_right + 110, 505, 40, 40) 

        # ALU Decoration
        alu_y = 530
        c.create_polygon(mid_x, alu_y-30, mid_x+50, alu_y+30, mid_x-50, alu_y+30, 
                         fill="#263238", outline="gray", width=2)
        c.create_text(mid_x, alu_y+10, text="ALU", fill="white", font=("Arial", 10, "bold"))


    def _draw_register(self, name, x, y, w, h):
        """Draws a 'Cyber' style register."""
        # Connection Line to Bus
        bus_x = 375
        if x < bus_x:
            self.canvas.create_line(x+w, y+h/2, bus_x, y+h/2, fill="#555", width=2)
        else:
            self.canvas.create_line(x, y+h/2, bus_x, y+h/2, fill="#555", width=2)

        # Register Box (Background)
        rect = self.canvas.create_rectangle(x, y, x+w, y+h, fill=THEME["reg_fill"], 
                                            outline=THEME["reg_border"], width=2, tags=f"REG_{name}")
        
        # Label (Top Left corner tag)
        self.canvas.create_text(x + 15, y - 10, text=name, fill=THEME["reg_border"], font=self.font_reg)
        
        # Value Text (Center)
        val_text = self.canvas.create_text(x + w/2, y + h/2, text="0000", fill="white", font=self.font_val)
        
        self.shapes[name] = rect
        self.texts[name] = val_text
        self.values[name] = {'val': 0, 'coords': (x, y, x+w, y+h)}


    def _draw_component(self, name, x, y, w, h, label):
        """Draws the Memory Block."""
        # Connection
        self.canvas.create_line(x+w/2, y+h, x+w/2, y+h+20, fill="#555", width=3) # Vertical line down to bus start
        
        rect = self.canvas.create_rectangle(x, y, x+w, y+h, fill="#263238", outline="white", width=2)
        self.canvas.create_text(x + w/2, y + h/2, text=label, fill="white", font=("Arial", 10, "bold"), justify="center")
        
        self.shapes[name] = rect
        self.values[name] = {'val': "Block", 'coords': (x, y, x+w, y+h)}

    # --- LOGIC ---
    def step_cycle(self):
        result = self.control_unit.next_cycle()
        self._process_result(result)
        self._update_display(result.get('changed', []))
        return result['halted']

    def step_instruction(self):
        halted = self.step_cycle()
        if halted: return
        while self.computer.get_register('SC') != 0:
            halted = self.step_cycle()
            if halted: break

    def toggle_run(self):
        if not self.is_running_fast:
            self.is_running_fast = True
            self.btn_run.config(text="■ STOP", bg="#ef5350")
            threading.Thread(target=self._run_loop, daemon=True).start()
        else:
            self.is_running_fast = False
            self.btn_run.config(text="⚡ FAST RUN", bg=THEME["btn_run"])

    def _run_loop(self):
        while self.is_running_fast:
            halted = self.step_cycle()
            time.sleep(0.05)
            if halted:
                self.is_running_fast = False
                self.btn_run.config(text="⚡ FAST RUN", bg=THEME["btn_run"])
                messagebox.showinfo("SYSTEM HALTED", "HLT INSTRUCTION ENCOUNTERED.")
                break

    def reset_simulation(self):
        """Resets the entire system and RELOADS THE PROGRAM."""
        # 1. Stop any running thread
        self.is_running_fast = False
        self.btn_run.config(text="⚡ FAST RUN", bg=THEME["btn_run"])
        
        # 2. Reset Hardware (Registers & Memory)
        # WARNING: This wipes memory, so we must reload the program!
        self.computer.reset() 
        
        # 3. RELOAD PROGRAM DATA (This is the critical fix)
        try:
            load_files_into_memory(self.computer, self.hex_file, self.data_file)
            print(f"System Reset: Reloaded {self.hex_file} and {self.data_file}")
        except Exception as e:
            messagebox.showerror("Reset Error", f"Failed to reload program: {e}")

        # 4. Reset Control Logic & Profiler
        self.control_unit.halted = False
        # Manually clear Control Unit internal state if needed (IR, etc are handled by next fetch)
        self.control_unit.ir = 0 
        self.profiler.reset()
        
        # 5. Set PC to start and update UI
        self.computer.set_register('PC', 0x100)
        self._update_display(init=True)
        self.lbl_micro_op.config(text="System Reset & Memory Reloaded")

    def _process_result(self, result):
        self.lbl_micro_op.config(text=f"> {result['micro_operation']}")
        self.lbl_instruction.config(text=f"IR: 0x{result['instruction']:04X}")

    def _update_display(self, changed_components=None, init=False):
        if changed_components is None: changed_components = []

        for reg in ['AR', 'PC', 'DR', 'AC', 'IR', 'TR', 'E', 'SC']:
            val = self.computer.get_register(reg)
            self.values[reg]['val'] = val
            
            # Format
            txt = f"{val:03X}" if reg in ['AR', 'PC'] else f"{val:04X}"
            if reg == 'E' or reg == 'SC': txt = f"{val}"
            
            if reg in self.texts:
                self.canvas.itemconfigure(self.texts[reg], text=txt)

            if reg in changed_components:
                self._flash_component(reg)

        if "M" in str(changed_components):
             self._flash_component("MEM")

        # Update Profiler
        metrics = self.profiler.get_metrics()
        self.lbl_cycles.config(text=f"CYCLES: {metrics['Total_Cycles']}")
        self.lbl_inst_count.config(text=f"INSTRUCTIONS: {metrics['Instructions_Executed']}")
        
        cpi = metrics['Total_Cycles'] / metrics['Instructions_Executed'] if metrics['Instructions_Executed'] > 0 else 0
        self.lbl_cpi.config(text=f"CPI: {cpi:.2f}")
        
        bw = metrics['Memory_Reads'] + metrics['Memory_Writes']
        self.lbl_mem_bw.config(text=f"BANDWIDTH: {bw}")

    def _flash_component(self, name):
        if name in self.shapes:
            self.canvas.itemconfigure(self.shapes[name], fill=THEME["flash_color"], outline="white")
            self.after(500, lambda: self.canvas.itemconfigure(
                self.shapes[name], fill=THEME["reg_fill"], outline=THEME["reg_border"] if name != "MEM" else "white"))

    def _on_mouse_hover(self, event):
        x, y = event.x, event.y
        found = False
        for name, data in self.values.items():
            x1, y1, x2, y2 = data['coords']
            if x1 <= x <= x2 and y1 <= y <= y2:
                val = data['val']
                if isinstance(val, int):
                    signed_val = val if val < 0x8000 else val - 0x10000
                    self.lbl_tooltip.config(text=f"[{name}] HEX: 0x{val:X} | DEC: {signed_val}", fg="white")
                else:
                    self.lbl_tooltip.config(text=f"[{name}] {val}", fg="white")
                found = True
                break
        if not found:
            self.lbl_tooltip.config(text="HOVER OVER A COMPONENT...", fg=THEME["bus_color"])

if __name__ == "__main__":
    profiler = Profiler()
    computer = Computer(profiler)
    control_unit = ControlUnit(computer, profiler)

    ASSEMBLY_FILE = "program.asm"
    HEX_FILE = "program.txt"
    DATA_FILE = "data.txt"

    if os.path.exists(ASSEMBLY_FILE):
        print("Initializing Assembler...")
        assemble_program(ASSEMBLY_FILE, HEX_FILE)
    
    try:
        load_files_into_memory(computer, HEX_FILE, DATA_FILE)
    except Exception as e:
        print(f"Error: {e}")

    computer.set_register('PC', 0x100)
    profiler.reset()

    # Pass the filenames to the GUI so it can reload them on reset
    app = ManoGUI(computer, control_unit, profiler, HEX_FILE, DATA_FILE)
    app.mainloop()
