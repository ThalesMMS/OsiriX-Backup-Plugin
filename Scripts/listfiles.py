import os

def list_structure(initial_folder="."):
    """
    Lists the folder and file structure starting from the specified folder.

    Args:
        initial_folder (str): The initial folder path. Defaults to the current folder (".").
    """
    output_file_name = "folder_structure.txt"
    with open(output_file_name, "w", encoding="utf-8") as file:
        for root, folders, files in os.walk(initial_folder):
            # Writes the current folder path
            file.write(f"Folder: {root}\n")

            # Writes the subfolders
            for folder in folders:
                file.write(f"  Subfolder: {folder}\n")

            # Writes the files
            for file_name in files:
                file.write(f"  File: {file_name}\n")

            file.write("-" * 40 + "\n")  # Adds a separator line

    print(f"Folder and file structure saved to '{output_file_name}'")

if __name__ == "__main__":
    list_structure()
