#main.py: The main entry point for the Mano Basic Computer Simulator.
 
#import os for file operations
import os

#import all necessary modules for the simulator
from mano_computer import Computer 
from CLI import CLIManager      
from control_unit import ControlUnit 
from profiler import Profiler, load_files_into_memory 
from assembler import assemble_program 
  

if __name__ == "__main__":

    # Initialize Profiler, Computer, and Control Unit
    profiler = Profiler()
    computer = Computer(profiler)
    control_unit = ControlUnit(computer, profiler)

    # Load assembly program and data into memory and create hex file for 
    # program output after translating assembly to machine code
    ASSEMBLY_FILE = "program.asm" # Source assembly file name
    HEX_FILE = "program.txt"      # The output file name

    # Check if assembly file exists before attempting to assemble. If it does,
    # assemble it into hex machine code. If not, assume hex file already exists.  
    if os.path.exists(ASSEMBLY_FILE):
        print(f"Assembly file found. Assembling {ASSEMBLY_FILE}...") # Run the assembler first
        if not assemble_program(ASSEMBLY_FILE, HEX_FILE):
            print("Assembly failed. Exiting.")
            exit()
            #If the assembler fails to convert the code (e.g due to a label error), 
            # the program prints an error and safely exits.
        print("Assembly successful. Loading generated hex...")
    
    # Load the data and the assembled program
    try:
        load_files_into_memory(computer, HEX_FILE, "data.txt")
        print("--- Program and data files loaded. ---")
    except Exception as e:
        print(f"Error loading files: {e}")
        exit()

    # Reset Profiler After Loading
    # this ensures that any loading operations do not affect profiling metrics (read/write)
    profiler.reset()
    print("--- Profiler reset. Metrics will now track execution only. ---")

    # Set the Program Counter to the start of our program
    # This will be overriden by the user later if needed
    computer.set_register('PC', 0x100)
    
    # Create the CLI, giving it access to all other modules
    cli = CLIManager(computer, control_unit, profiler)
    
    # Start the simulator by calling the CLI loop
    print("--- Mano Basic Computer Simulator is ONLINE ---")
    cli.start_cli()